//! The in-memory matcher, same rules as srvgo/mem.go.

pub const MLAT: f64 = 111132.0;
pub const CELL: f64 = 0.02;

#[derive(Clone, Copy, Default)]
pub struct Pt {
    pub x: f64,
    pub y: f64,
}

pub fn mlon(y: f64) -> f64 {
    111320.0 * libm::cos(y * core::f64::consts::PI / 180.0)
}

pub fn cell_of(p: Pt) -> (i32, i32) {
    (libm::floor(p.x / CELL) as i32, libm::floor(p.y / CELL) as i32)
}

/// Every grid cell within `radius` km of the line.
pub fn cells(pts: &[Pt], radius: f64) -> Vec<(i32, i32)> {
    let mut out = Vec::new();
    for w in pts.windows(2) {
        let (a, b) = (w[0], w[1]);
        let (dy, dx) = (radius * 1000.0 / MLAT, radius * 1000.0 / mlon(a.y));
        let lo = cell_of(Pt { x: a.x.min(b.x) - dx, y: a.y.min(b.y) - dy });
        let hi = cell_of(Pt { x: a.x.max(b.x) + dx, y: a.y.max(b.y) + dy });
        for ix in lo.0..=hi.0 {
            for iy in lo.1..=hi.1 {
                out.push((ix, iy));
            }
        }
    }
    out.sort_unstable();
    out.dedup();
    out
}

/// Distance in metres from p to the line, and the position (0..1) along it.
pub fn locate(pts: &[Pt], p: Pt) -> (f64, f64) {
    let kx = mlon(p.y);
    let (mut best, mut at, mut along) = (f64::MAX, 0.0, 0.0);
    for w in pts.windows(2) {
        let (a, b) = (w[0], w[1]);
        let (mx, my) = ((b.x - a.x) * kx, (b.y - a.y) * MLAT);
        let (px, py) = ((p.x - a.x) * kx, (p.y - a.y) * MLAT);
        let l2 = mx * mx + my * my;
        let u = if l2 > 0.0 { ((px * mx + py * my) / l2).clamp(0.0, 1.0) } else { 0.0 };
        let l = libm::sqrt(l2);
        let d = (px - u * mx) * (px - u * mx) + (py - u * my) * (py - u * my);
        if d < best {
            best = d;
            at = along + u * l;
        }
        along += l;
    }
    if along > 0.0 {
        at /= along;
    }
    (libm::sqrt(best), at)
}

#[derive(Default, Clone)]
pub struct Person {
    pub female: bool,
    pub women_only: bool,
    pub ally: bool,
    pub groups: Vec<u32>,
    pub favs: Vec<u32>,
    pub blocks: Vec<u32>,
}

pub struct Route<'a> {
    pub driver: u32,
    pub layer: i32,
    pub group: i64,
    pub booked: &'a [u32],
}

/// Every rule about people: layers, blocks, ally, women only for the whole car.
pub fn visible<'a>(person: impl Fn(u32) -> &'a Person, r: &Route, p: u32, layer: i32, ally: bool) -> bool {
    if p == r.driver {
        return false;
    }
    let (d, u) = (person(r.driver), person(p));
    if r.layer != 2 && !d.favs.contains(&p) && !(r.layer == 1 && r.group >= 0 && u.groups.contains(&(r.group as u32))) {
        return false;
    }
    if layer != 2 && !u.favs.contains(&r.driver) && !(layer == 1 && u.groups.iter().any(|g| d.groups.contains(g))) {
        return false;
    }
    if ally && !d.ally {
        return false;
    }
    if d.blocks.contains(&p) || u.blocks.contains(&r.driver) || r.booked.contains(&p) {
        return false;
    }
    let car: Vec<u32> = [r.driver, p].iter().chain(r.booked).copied().collect();
    for &a in &car {
        if person(a).women_only && car.iter().any(|&b| b != a && !person(b).female) {
            return false;
        }
    }
    true
}

pub fn shared_km(pts: &[Pt], radius_km: f64, km: f64, o: Pt, d: Pt) -> f64 {
    let (do_, fo) = locate(pts, o);
    if do_ <= radius_km * 1000.0 {
        let (dd, fd) = locate(pts, d);
        if dd <= radius_km * 1000.0 && fo < fd {
            return (fd - fo) * km;
        }
    }
    -1.0
}
