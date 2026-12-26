//! Rust bench server: the same design as srvgo in tuned mode.

use std::collections::HashMap;
use std::sync::{Arc, RwLock};

use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::{Query, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::{any, get, post};
use axum::{Json, Router};
use deadpool_postgres::{Manager, Pool};
use matchcore::{cell_of, cells, locate, shared_km, visible, Person, Pt, Route};
use serde_json::json;
use tokio::sync::broadcast;
use uuid::Uuid;

const NOW: i64 = 1798848000;
const ACCEPT_SQL: &str = include_str!("../../srvgo/accept.sql");

struct Tmpl {
    driver: u32,
    pts: Vec<Pt>,
    km: f64,
    radius: f64,
    layer: i32,
    group: i64,
    lug: i32,
    lug_cap: i32,
    trips: Vec<u32>,
}

struct Trip {
    tmpl: usize,
    earliest: i64,
    latest: i64,
    seats: i32,
    booked: Vec<u32>,
}

struct Wreq {
    id: u32,
    user: u32,
    seats: i32,
    lug: i32,
    layer: i32,
    ally: bool,
    o: Pt,
    d: Pt,
    from: i64,
    to: i64,
}

#[derive(Default)]
struct Mem {
    users: Vec<Person>,
    held: Vec<Vec<(i64, i64)>>,
    tmpls: Vec<Tmpl>,
    trips: HashMap<u32, Trip>,
    grid: HashMap<(i32, i32), Vec<usize>>,
    reqs: Vec<Wreq>,
}

impl Mem {
    fn span(&self, t: &Trip) -> (i64, i64) {
        (t.earliest, t.latest + (self.tmpls[t.tmpl].km as i64).max(1) * 60)
    }
    fn holds(&self, p: u32, t: &Trip) -> bool {
        let a = self.span(t);
        self.held[p as usize].iter().any(|b| b.0 < a.1 && a.0 < b.1)
    }
    fn ok(&self, t: &Tmpl, booked: &[u32], p: u32, layer: i32, ally: bool) -> bool {
        let r = Route { driver: t.driver, layer: t.layer, group: t.group, booked };
        visible(|i| &self.users[i as usize], &r, p, layer, ally)
    }
    fn index(&mut self, i: usize) {
        for c in cells(&self.tmpls[i].pts, self.tmpls[i].radius) {
            self.grid.entry(c).or_default().push(i);
        }
    }
    fn took(&mut self, trip: u32, p: u32, seats: i32) {
        let span = match self.trips.get(&trip) {
            Some(t) => self.span(t),
            None => return,
        };
        let t = self.trips.get_mut(&trip).unwrap();
        t.seats -= seats;
        t.booked.push(p);
        self.held[p as usize].push(span);
    }

    #[allow(clippy::too_many_arguments)]
    fn search(&self, user: u32, seats: i32, lug: i32, lugn: i32, layer: i32, ally: bool, o: Pt, d: Pt, from: i64, to: i64, km: f64) -> Vec<u32> {
        let mut hits: Vec<(f64, u32)> = Vec::new();
        for &ti in self.grid.get(&cell_of(o)).map(Vec::as_slice).unwrap_or(&[]) {
            let t = &self.tmpls[ti];
            let mut shared: Option<f64> = None;
            for id in &t.trips {
                let trip = &self.trips[id];
                if trip.earliest > to || trip.latest < from || trip.earliest <= NOW || trip.seats < seats || t.lug < lug || t.lug_cap < lugn {
                    continue;
                }
                if !self.ok(t, &trip.booked, user, layer, ally) || self.holds(user, trip) {
                    continue;
                }
                let s = *shared.get_or_insert_with(|| shared_km(&t.pts, t.radius, t.km, o, d));
                if s < (0.2 * km).max(1.0) {
                    break;
                }
                hits.push((s, *id));
            }
        }
        hits.sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then(a.1.cmp(&b.1)));
        hits.iter().take(20).map(|h| h.1).collect()
    }

    fn waiting(&self, trip_id: u32) -> Vec<u32> {
        let mut out = Vec::new();
        let Some(o) = self.trips.get(&trip_id) else { return out };
        let t = &self.tmpls[o.tmpl];
        for r in &self.reqs {
            if r.to <= NOW || r.from > o.latest || r.to < o.earliest || r.seats > o.seats || t.lug < r.lug {
                continue;
            }
            if !self.ok(t, &o.booked, r.user, r.layer, r.ally) {
                continue;
            }
            let (do_, fo) = locate(&t.pts, r.o);
            if do_ > t.radius * 1000.0 {
                continue;
            }
            let (dd, fd) = locate(&t.pts, r.d);
            if dd > t.radius * 1000.0 || fo >= fd {
                continue;
            }
            out.push(r.id);
            if out.len() == 20 {
                break;
            }
        }
        out
    }
}

struct App {
    db: Pool,
    mem: RwLock<Mem>,
    hub: RwLock<HashMap<u32, broadcast::Sender<Arc<str>>>>,
    sql: HashMap<String, String>,
}

type S = State<Arc<App>>;
type Params = Query<HashMap<String, String>>;
type Res = Result<Response, Response>;

fn fail(e: impl std::fmt::Display) -> Response {
    eprintln!("{e}");
    (StatusCode::INTERNAL_SERVER_ERROR, e.to_string()).into_response()
}

fn n<T: std::str::FromStr + Default>(q: &HashMap<String, String>, k: &str) -> T {
    q.get(k).and_then(|v| v.parse().ok()).unwrap_or_default()
}

fn uid(kind: u32, i: u32) -> String {
    format!("{kind:08}-0000-4000-8000-{i:012}")
}
fn idx(s: &str) -> u32 {
    s[s.len() - 12..].parse().unwrap()
}
fn wkt(s: &str) -> Vec<Pt> {
    let inner = &s[s.find('(').unwrap() + 1..s.len() - 1];
    inner
        .split(',')
        .map(|p| {
            let (a, b) = p.split_once(' ').unwrap();
            Pt { x: a.parse().unwrap(), y: b.parse().unwrap() }
        })
        .collect()
}

async fn search(State(app): S, Query(q): Params) -> Json<serde_json::Value> {
    let ids = app.mem.read().unwrap().search(
        n(&q, "u"),
        n(&q, "seats"),
        n(&q, "lug"),
        n(&q, "lugn"),
        n(&q, "layer"),
        n::<u8>(&q, "ally") == 1,
        Pt { x: n(&q, "olon"), y: n(&q, "olat") },
        Pt { x: n(&q, "dlon"), y: n(&q, "dlat") },
        n(&q, "from"),
        n(&q, "to"),
        n(&q, "km"),
    );
    Json(json!({ "ids": ids }))
}

async fn publish_trip(State(app): S, Query(q): Params, body: String) -> Res {
    let (id, d, km, from): (u32, u32, f64, i64) = (n(&q, "trip"), n(&q, "driver"), n(&q, "km"), n(&q, "from"));
    let line = format!("SRID=4326;LINESTRING({body})");
    let pts = wkt(&line);
    let pt = |p: Pt| format!("SRID=4326;POINT({:.6} {:.6})", p.x, p.y);
    let (o, e) = (pt(pts[0]), pt(pts[pts.len() - 1]));
    let min = (km as i32).max(1);
    let mut c = app.db.get().await.map_err(fail)?;
    let tx = c.transaction().await.map_err(fail)?;
    // Values come from the bench load generator and are numbers or fixed text.
    tx.batch_execute(&format!(
        "INSERT INTO route_templates (id, driver_id, origin, destination, origin_label, destination_label, route_geom, route_km, route_min, seats, osrm_data_version, vehicle_id) \
         VALUES ('{tid}','{drv}','{o}','{e}','a','b','{line}',{km},{min},3,'bench','{veh}'); \
         INSERT INTO trip_occurrences (id, template_id, service_date, depart_earliest, depart_latest, seats_total, seats_free, template_revision, route_geom, route_km, route_min, pricing_mode, vehicle_id, luggage, luggage_capacity) \
         VALUES ('{trip}','{tid}', to_timestamp({from})::date, to_timestamp({from}), to_timestamp({from}+900), 3,3,1,'{line}',{km},{min},'formula','{veh}','bulky',2)",
        tid = uid(4, id), drv = uid(1, d), veh = uid(5, d), trip = uid(3, id),
    ))
    .await
    .map_err(fail)?;
    tx.commit().await.map_err(fail)?;
    let row = c
        .query_one(&format!("SELECT notify_radius_km::float8 FROM driver_profiles WHERE user_id='{}'", uid(1, d)), &[])
        .await
        .map_err(fail)?;
    let ids = {
        let mut m = app.mem.write().unwrap();
        let ti = m.tmpls.len();
        m.tmpls.push(Tmpl { driver: d, pts, km, radius: row.get(0), layer: 2, group: -1, lug: 3, lug_cap: 2, trips: vec![id] });
        m.trips.insert(id, Trip { tmpl: ti, earliest: from, latest: from + 900, seats: 3, booked: vec![] });
        m.index(ti);
        m.waiting(id)
    };
    Ok(Json(json!({ "ids": ids })).into_response())
}

async fn book(app: &App, trip: u32, user: u32, seats: i32) -> Result<bool, Box<dyn std::error::Error + Send + Sync>> {
    let id = |kind, i| Uuid::parse_str(&uid(kind, i)).unwrap();
    let (u, t, us, ts) = (id(1, user), id(3, trip), uid(1, user), uid(3, trip));
    let mut c = app.db.get().await?;
    let tx = c.transaction().await?;
    // Prepared once per connection, as pgx does for the Go server.
    macro_rules! st {
        ($n:literal) => {
            tx.prepare_cached(&app.sql[$n]).await?
        };
    }
    tx.query(&st!("lock_passenger"), &[&us]).await?;
    let row = tx.query_one(&st!("lock_trip"), &[&t]).await?;
    let (free, driver): (i32, &str) = (row.get(0), row.get(1));
    if free < seats {
        return Ok(false);
    }
    let driver = Uuid::parse_str(driver)?;
    if !tx.query_one(&st!("allowed"), &[&driver, &u, &t]).await?.get::<_, bool>(0) {
        return Ok(false);
    }
    tx.execute(&st!("book"), &[&u, &t, &seats]).await?;
    tx.execute(&st!("take"), &[&t, &seats]).await?;
    tx.execute(&st!("outbox"), &[&ts, &us]).await?;
    tx.commit().await?;
    Ok(true)
}

async fn accept(State(app): S, Query(q): Params) -> Res {
    let (trip, user, seats): (u32, u32, i32) = (n(&q, "trip"), n(&q, "u"), n::<i32>(&q, "seats").max(1));
    if !book(&app, trip, user, seats).await.map_err(fail)? {
        return Ok(StatusCode::CONFLICT.into_response());
    }
    app.mem.write().unwrap().took(trip, user, seats);
    Ok(Json(json!({"ok": true})).into_response())
}

fn member(app: &App, trip: u32, user: u32) -> bool {
    let m = app.mem.read().unwrap();
    m.trips.get(&trip).is_some_and(|t| m.tmpls[t.tmpl].driver == user || t.booked.contains(&user))
}

async fn pos(State(app): S, Query(q): Params) -> StatusCode {
    let (trip, user): (u32, u32) = (n(&q, "trip"), n(&q, "u"));
    if !member(&app, trip, user) {
        return StatusCode::FORBIDDEN;
    }
    if let Some(tx) = app.hub.read().unwrap().get(&trip) {
        let msg = format!(
            "{{\"trip\":{trip},\"lat\":{},\"lon\":{},\"t\":{}}}",
            n::<f64>(&q, "lat"),
            n::<f64>(&q, "lon"),
            n::<i64>(&q, "t")
        );
        let _ = tx.send(msg.into());
    }
    StatusCode::NO_CONTENT
}

async fn socket(State(app): S, Query(q): Params, ws: WebSocketUpgrade) -> Response {
    let (trip, user): (u32, u32) = (n(&q, "trip"), n(&q, "u"));
    if !member(&app, trip, user) {
        return StatusCode::FORBIDDEN.into_response();
    }
    let rx = app.hub.write().unwrap().entry(trip).or_insert_with(|| broadcast::channel(16).0).subscribe();
    // Small buffers: the default 128 KB per socket is wasted on 60 byte frames.
    ws.read_buffer_size(4096).write_buffer_size(0).on_upgrade(move |s| forward(s, rx))
}

async fn forward(mut s: WebSocket, mut rx: broadcast::Receiver<Arc<str>>) {
    loop {
        tokio::select! {
            m = rx.recv() => match m {
                Ok(m) => if s.send(Message::Text(m.to_string().into())).await.is_err() { return },
                Err(broadcast::error::RecvError::Lagged(_)) => {}
                Err(_) => return,
            },
            m = s.recv() => if !matches!(m, Some(Ok(_))) { return },
        }
    }
}

async fn load(db: &Pool) -> Result<Mem, Box<dyn std::error::Error + Send + Sync>> {
    let c = db.get().await?;
    let mut m = Mem::default();
    for r in c.query("SELECT gender, women_only, ally FROM users ORDER BY id", &[]).await? {
        m.users.push(Person { female: r.get::<_, &str>(0) == "female", women_only: r.get(1), ally: r.get(2), ..Default::default() });
    }
    m.held = vec![Vec::new(); m.users.len()];
    let pair = |r: &tokio_postgres::Row| (idx(r.get(0)), idx(r.get(1)));
    for r in c.query("SELECT user_id::text, group_id::text FROM group_members WHERE left_at IS NULL", &[]).await? {
        let (u, g) = pair(&r);
        m.users[u as usize].groups.push(g);
    }
    for r in c.query("SELECT owner_id::text, other_id::text FROM bench_favourites", &[]).await? {
        let (u, v) = pair(&r);
        m.users[u as usize].favs.push(v);
    }
    for r in c.query("SELECT blocker_id::text, blocked_id::text FROM blocks", &[]).await? {
        let (u, v) = pair(&r);
        m.users[u as usize].blocks.push(v);
    }
    let mut by_id = HashMap::new();
    for r in c.query("SELECT t.id::text, t.driver_id::text, t.group_id::text, t.layer::int4, t.route_km::float8, d.notify_radius_km::float8, ST_AsText(t.route_geom) \
        FROM route_templates t JOIN driver_profiles d ON d.user_id = t.driver_id WHERE t.active", &[]).await? {
        by_id.insert(idx(r.get(0)), m.tmpls.len());
        m.tmpls.push(Tmpl {
            driver: idx(r.get(1)),
            group: r.get::<_, Option<&str>>(2).map_or(-1, |g| idx(g) as i64),
            layer: r.get(3),
            km: r.get(4),
            radius: r.get(5),
            pts: wkt(r.get(6)),
            lug: 0,
            lug_cap: 0,
            trips: vec![],
        });
        m.index(m.tmpls.len() - 1);
    }
    for r in c.query("SELECT id::text, template_id::text, extract(epoch FROM depart_earliest)::int8, extract(epoch FROM depart_latest)::int8, \
        seats_free, (array_position(enum_range(NULL::luggage_size), luggage)-1)::int4, luggage_capacity::int4 FROM trip_occurrences WHERE status='scheduled' ORDER BY id", &[]).await? {
        let (id, ti) = (idx(r.get(0)), by_id[&idx(r.get(1))]);
        m.tmpls[ti].lug = r.get(5);
        m.tmpls[ti].lug_cap = r.get(6);
        m.tmpls[ti].trips.push(id);
        m.trips.insert(id, Trip { tmpl: ti, earliest: r.get(2), latest: r.get(3), seats: r.get(4), booked: vec![] });
    }
    for r in c.query("SELECT occurrence_id::text, passenger_id::text FROM bookings WHERE status='confirmed'", &[]).await? {
        let (t, u) = pair(&r);
        m.took(t, u, 0);
    }
    for r in c.query("SELECT id::text, passenger_id::text, seats, (array_position(enum_range(NULL::luggage_size), luggage)-1)::int4, layer::int4, ally, \
        ST_X(origin), ST_Y(origin), ST_X(destination), ST_Y(destination), extract(epoch FROM window_start)::int8, extract(epoch FROM window_end)::int8 \
        FROM ride_requests WHERE status='open' ORDER BY created_at, id", &[]).await? {
        m.reqs.push(Wreq {
            id: idx(r.get(0)),
            user: idx(r.get(1)),
            seats: r.get(2),
            lug: r.get(3),
            layer: r.get(4),
            ally: r.get(5),
            o: Pt { x: r.get(6), y: r.get(7) },
            d: Pt { x: r.get(8), y: r.get(9) },
            from: r.get(10),
            to: r.get(11),
        });
    }
    Ok(m)
}

#[tokio::main]
async fn main() {
    let url = std::env::var("DATABASE_URL").unwrap();
    let url = url.split("&pool_max_conns").next().unwrap().to_string();
    let size: usize = std::env::var("POOL").ok().and_then(|v| v.parse().ok()).unwrap_or(8);
    let mgr = Manager::new(url.parse().unwrap(), tokio_postgres::NoTls);
    let db = Pool::builder(mgr).max_size(size).build().unwrap();
    let mem = load(&db).await.unwrap();
    let sql = ACCEPT_SQL
        .split("-- name: ")
        .skip(1)
        .map(|b| {
            let (name, s) = b.split_once('\n').unwrap();
            (name.to_string(), s.trim().trim_end_matches(';').to_string())
        })
        .collect();
    let app = Arc::new(App { db, mem: RwLock::new(mem), hub: Default::default(), sql });
    let router = Router::new()
        .route("/search", get(search))
        .route("/publish", post(publish_trip))
        .route("/accept", post(accept))
        .route("/pos", post(pos))
        .route("/ws", any(socket))
        .route("/health", get(|| async {}))
        .with_state(app);
    let l = tokio::net::TcpListener::bind("0.0.0.0:8080").await.unwrap();
    axum::serve(l, router).await.unwrap();
}
