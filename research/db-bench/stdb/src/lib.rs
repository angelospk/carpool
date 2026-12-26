//! The same matcher inside SpacetimeDB. It has no geo index, so the grid is a table.

use matchcore::{cell_of, cells, locate, shared_km, visible, Person as P, Pt, Route};
use spacetimedb::{procedure, reducer, table, ProcedureContext, ReducerContext, SpacetimeType, Table, TxContext};
use std::collections::HashMap;

const NOW: i64 = 1798848000;

#[derive(SpacetimeType, Clone)]
pub struct Point {
    x: f64,
    y: f64,
}

#[derive(SpacetimeType, Clone)]
pub struct Span {
    from: i64,
    to: i64,
}

#[table(accessor = person)]
pub struct Person {
    #[primary_key]
    id: u32,
    female: bool,
    women_only: bool,
    ally: bool,
    groups: Vec<u32>,
    favs: Vec<u32>,
    blocks: Vec<u32>,
    held: Vec<Span>,
}

#[table(accessor = tmpl)]
#[derive(Clone)]
pub struct Tmpl {
    #[primary_key]
    id: u32,
    driver: u32,
    pts: Vec<Point>,
    km: f64,
    radius: f64,
    layer: i32,
    group: i64,
    lug: i32,
    lug_cap: i32,
}

#[table(accessor = trip)]
#[derive(Clone)]
pub struct Trip {
    #[primary_key]
    id: u32,
    #[index(btree)]
    tmpl: u32,
    earliest: i64,
    latest: i64,
    seats: i32,
    booked: Vec<u32>,
}

#[table(accessor = cell)]
pub struct Cell {
    #[index(btree)]
    key: u64,
    tmpl: u32,
}

#[table(accessor = wreq)]
#[derive(Clone)]
pub struct Wreq {
    #[primary_key]
    id: u32,
    user: u32,
    seats: i32,
    lug: i32,
    layer: i32,
    ally: bool,
    o: Point,
    d: Point,
    from: i64,
    to: i64,
}

/// Public so clients can subscribe. In a real app this needs row level security:
/// as it stands any client may subscribe to any trip.
#[table(accessor = live_pos, public)]
pub struct LivePos {
    #[primary_key]
    trip: u32,
    lat: f64,
    lon: f64,
    t: i64,
}

#[table(accessor = booking)]
pub struct Booking {
    #[primary_key]
    #[auto_inc]
    id: u64,
    #[index(btree)]
    trip: u32,
    user: u32,
}

fn key((x, y): (i32, i32)) -> u64 {
    ((x as u32 as u64) << 32) | (y as u32 as u64)
}

fn pts(v: &[Point]) -> Vec<Pt> {
    v.iter().map(|p| Pt { x: p.x, y: p.y }).collect()
}

fn index(db: &spacetimedb::Local, t: &Tmpl) {
    for c in cells(&pts(&t.pts), t.radius) {
        db.cell().insert(Cell { key: key(c), tmpl: t.id });
    }
}

#[reducer]
pub fn load_people(ctx: &ReducerContext, rows: Vec<Person>) {
    for r in rows {
        ctx.db.person().insert(r);
    }
}

#[reducer]
pub fn load_tmpls(ctx: &ReducerContext, rows: Vec<Tmpl>) {
    for r in rows {
        index(&ctx.db, &r);
        ctx.db.tmpl().insert(r);
    }
}

#[reducer]
pub fn load_trips(ctx: &ReducerContext, rows: Vec<Trip>) {
    for r in rows {
        for p in &r.booked {
            hold(ctx, *p, &r);
        }
        ctx.db.trip().insert(r);
    }
}

#[reducer]
pub fn load_reqs(ctx: &ReducerContext, rows: Vec<Wreq>) {
    for r in rows {
        ctx.db.wreq().insert(r);
    }
}

fn span(db: &spacetimedb::Local, t: &Trip) -> Span {
    let km = db.tmpl().id().find(t.tmpl).unwrap().km;
    Span { from: t.earliest, to: t.latest + (km as i64).max(1) * 60 }
}

fn hold(ctx: &ReducerContext, p: u32, t: &Trip) {
    let s = span(&ctx.db, t);
    let mut u = ctx.db.person().id().find(p).unwrap();
    u.held.push(s);
    ctx.db.person().id().update(u);
}

fn holds(u: &Person, a: &Span) -> bool {
    u.held.iter().any(|b| b.from < a.to && a.from < b.to)
}

/// Rows are decoded once per transaction, however many trips mention the person.
struct People(HashMap<u32, (P, Vec<Span>)>);

impl People {
    fn need(&mut self, db: &spacetimedb::LocalReadOnly, id: u32) {
        self.0.entry(id).or_insert_with(|| {
            let r = db.person().id().find(id).unwrap();
            (P { female: r.female, women_only: r.women_only, ally: r.ally, groups: r.groups, favs: r.favs, blocks: r.blocks }, r.held)
        });
    }
}

#[allow(clippy::too_many_arguments)]
#[procedure]
pub fn search(
    ctx: &mut ProcedureContext,
    user: u32,
    seats: i32,
    lug: i32,
    lugn: i32,
    layer: i32,
    ally: bool,
    olon: f64,
    olat: f64,
    dlon: f64,
    dlat: f64,
    from: i64,
    to: i64,
    km: f64,
) -> Vec<u32> {
    let (o, d) = (Pt { x: olon, y: olat }, Pt { x: dlon, y: dlat });
    ctx.with_tx(|tx: &TxContext| {
        let db = &tx.db;
        let me = db.person().id().find(user).unwrap();
        let held = me.held.clone();
        let mut hits: Vec<(f64, u32)> = Vec::new();
        let mut people: HashMap<u32, P> = HashMap::new();
        people.insert(user, P { female: me.female, women_only: me.women_only, ally: me.ally, groups: me.groups, favs: me.favs, blocks: me.blocks });
        let load = |people: &mut HashMap<u32, P>, id: u32| {
            people.entry(id).or_insert_with(|| {
                let r = db.person().id().find(id).unwrap();
                P { female: r.female, women_only: r.women_only, ally: r.ally, groups: r.groups, favs: r.favs, blocks: r.blocks }
            });
        };
        for c in db.cell().key().filter(key(cell_of(o))) {
            let t = db.tmpl().id().find(c.tmpl).unwrap();
            if t.lug < lug || t.lug_cap < lugn {
                continue;
            }
            let mut shared: Option<f64> = None;
            for trip in db.trip().tmpl().filter(t.id) {
                if trip.earliest > to || trip.latest < from || trip.earliest <= NOW || trip.seats < seats {
                    continue;
                }
                load(&mut people, t.driver);
                for &b in &trip.booked {
                    load(&mut people, b);
                }
                let r = Route { driver: t.driver, layer: t.layer, group: t.group, booked: &trip.booked };
                if !visible(|i| &people[&i], &r, user, layer, ally) {
                    continue;
                }
                let a = Span { from: trip.earliest, to: trip.latest + (t.km as i64).max(1) * 60 };
                if held.iter().any(|b| b.from < a.to && a.from < b.to) {
                    continue;
                }
                let s = *shared.get_or_insert_with(|| shared_km(&pts(&t.pts), t.radius, t.km, o, d));
                if s < (0.2 * km).max(1.0) {
                    break;
                }
                hits.push((s, trip.id));
            }
        }
        hits.sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then(a.1.cmp(&b.1)));
        hits.iter().take(20).map(|h| h.1).collect()
    })
}

fn allowed(ctx: &ReducerContext, t: &Tmpl, booked: &[u32], p: u32, layer: i32, ally: bool) -> bool {
    let mut people: HashMap<u32, P> = HashMap::new();
    for id in [t.driver, p].iter().chain(booked) {
        let r = ctx.db.person().id().find(*id).unwrap();
        people.insert(*id, P { female: r.female, women_only: r.women_only, ally: r.ally, groups: r.groups, favs: r.favs, blocks: r.blocks });
    }
    visible(|i| &people[&i], &Route { driver: t.driver, layer: t.layer, group: t.group, booked }, p, layer, ally)
}

/// Stores a route and returns (through HTTP status only) nothing; matches are
/// computed here and written to the log table the caller reads.
#[allow(clippy::too_many_arguments)]
#[procedure]
pub fn publish(ctx: &mut ProcedureContext, id: u32, driver: u32, line: Vec<Point>, km: f64, radius: f64, from: i64) -> Vec<u32> {
    let tid = 10_000_000 + id;
    ctx.with_tx(|tx: &TxContext| {
        let t = Tmpl { id: tid, driver, pts: line.clone(), km, radius, layer: 2, group: -1, lug: 3, lug_cap: 2 };
        index(&tx.db, &t);
        tx.db.tmpl().insert(t.clone());
        let o = tx.db.trip().insert(Trip { id, tmpl: tid, earliest: from, latest: from + 900, seats: 3, booked: vec![] });
        let route = pts(&t.pts);
        let mut reqs: Vec<Wreq> = tx.db.wreq().iter().filter(|r| r.to > NOW && r.from <= o.latest && r.to >= o.earliest && r.seats <= o.seats).collect();
        reqs.sort_unstable_by_key(|r| r.id);
        let mut out = Vec::new();
        for r in reqs {
            let mut people: HashMap<u32, P> = HashMap::new();
            for id in [driver, r.user] {
                let u = tx.db.person().id().find(id).unwrap();
                people.insert(id, P { female: u.female, women_only: u.women_only, ally: u.ally, groups: u.groups, favs: u.favs, blocks: u.blocks });
            }
            if !visible(|i| &people[&i], &Route { driver, layer: 2, group: -1, booked: &[] }, r.user, r.layer, r.ally) {
                continue;
            }
            let (a, fo) = locate(&route, Pt { x: r.o.x, y: r.o.y });
            if a > radius * 1000.0 {
                continue;
            }
            let (b, fd) = locate(&route, Pt { x: r.d.x, y: r.d.y });
            if b > radius * 1000.0 || fo >= fd {
                continue;
            }
            out.push(r.id);
            if out.len() == 20 {
                break;
            }
        }
        out
    })
}

/// An error rolls the whole reducer back, so a seat cannot be taken twice.
#[reducer]
pub fn accept(ctx: &ReducerContext, trip: u32, user: u32, seats: i32) -> Result<(), String> {
    let mut o = ctx.db.trip().id().find(trip).ok_or("no trip")?;
    if o.seats < seats {
        return Err("full".into());
    }
    let t = ctx.db.tmpl().id().find(o.tmpl).unwrap();
    // As in the SQL servers: the women only rule and one seat per car.
    let mut car = vec![t.driver, user];
    car.extend(&o.booked);
    let rows: Vec<Person> = car.iter().map(|i| ctx.db.person().id().find(*i).unwrap()).collect();
    if o.booked.contains(&user) || rows.iter().any(|a| a.women_only && rows.iter().any(|b| b.id != a.id && !b.female)) {
        return Err("not allowed".into());
    }
    o.seats -= seats;
    o.booked.push(user);
    hold(ctx, user, &o);
    ctx.db.booking().insert(Booking { id: 0, trip, user });
    ctx.db.trip().id().update(o);
    Ok(())
}

#[reducer]
pub fn pos(ctx: &ReducerContext, trip: u32, user: u32, lat: f64, lon: f64, t: i64) -> Result<(), String> {
    let o = ctx.db.trip().id().find(trip).ok_or("no trip")?;
    let driver = ctx.db.tmpl().id().find(o.tmpl).unwrap().driver;
    if driver != user && !o.booked.contains(&user) {
        return Err("not on this trip".into());
    }
    let row = LivePos { trip, lat, lon, t };
    if ctx.db.live_pos().trip().find(trip).is_some() {
        ctx.db.live_pos().trip().update(row);
    } else {
        ctx.db.live_pos().insert(row);
    }
    Ok(())
}
