"""OSM geometry acquisition, parsing and height rasterisation for the radmap study.

Search order (Advisor-approved protocol deviation):
 1. existing OSM_Scenes_ODbL_v1.0.0.zip or *.osm files anywhere on the workstation
    (Downloads, Documents, Desktop, work dir, repo)
 2. public OpenStreetMap Overpass API for the three ROI bounding boxes
 3. fallback: height raster derived from the deposited KBS obstacleMask (flagged)
"""
import os, sys, glob, json, re, time, math, zipfile, urllib.request, urllib.parse, datetime
import numpy as np
from radmap_common import (CITIES, CITY_ORDER, city_center, latlon_to_xy, xy_to_latlon,
                           radmap_dir, load_mat, struct_to_dict, kbs_case_paths, work_root)

OSM_NAMES = {"Chicago": ["chicago.osm", "Chicago.osm"],
             "SaoPaulo": ["SaoPaulo.osm", "saopaulo.osm", "AvenidaPaulista.osm"],
             "Tokyo": ["Tokyo.osm", "tokyo.osm", "Shinjuku.osm"]}
OVERPASS_MIRRORS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
    "https://overpass.openstreetmap.fr/api/interpreter",
]


def _log(*a):
    print(*a, flush=True)


def search_workstation():
    """Search common locations for the OSM bundle or raw .osm extracts."""
    home = os.path.expanduser("~")
    roots = [os.path.join(home, "Downloads"), os.path.join(home, "Documents"),
             os.path.join(home, "Desktop"), os.path.join(home, "OneDrive"),
             work_root()]
    found = {"zips": [], "osm": []}
    seen = set()
    for r in roots:
        if not os.path.isdir(r) or r in seen:
            continue
        seen.add(r)
        for dp, dn, fn in os.walk(r):
            if dp.count(os.sep) - r.count(os.sep) > 5:
                dn[:] = []
                continue
            if ".git" in dp.split(os.sep):
                dn[:] = []
                continue
            for f in fn:
                fl = f.lower()
                fp = os.path.join(dp, f)
                if "osm_scenes" in fl and fl.endswith(".zip"):
                    found["zips"].append(fp)
                elif fl.endswith(".osm"):
                    found["osm"].append(fp)
    return found


def extract_bundle(zip_path, dest_dir):
    """Extract OSM_Scenes_ODbL zip into work/radmap/osm/bundle and return {city: path}."""
    os.makedirs(dest_dir, exist_ok=True)
    with zipfile.ZipFile(zip_path) as z:
        z.extractall(dest_dir)
    out = {}
    for dp, dn, fn in os.walk(dest_dir):
        for f in fn:
            if f.lower().endswith(".osm"):
                for city, names in OSM_NAMES.items():
                    if f in names or f.lower() in [n.lower() for n in names]:
                        out.setdefault(city, os.path.join(dp, f))
    return out


def locate_or_fetch_osm():
    """Return {city: {'path':..., 'source':..., 'extract_date':...}} for the three cities."""
    osm_dir = radmap_dir("osm")
    prov_path = os.path.join(osm_dir, "osm_sources.json")
    prov = {}
    if os.path.isfile(prov_path):
        try:
            prov = json.load(open(prov_path, "r", encoding="utf-8"))
        except Exception:
            prov = {}
    # 1. already cached?
    ok = all(prov.get(c, {}).get("path") and os.path.isfile(prov[c]["path"]) for c in CITY_ORDER)
    if ok:
        return prov
    # 2. workstation search
    found = search_workstation()
    _log("workstation search: zips=%s osm=%s" % (found["zips"][:5], found["osm"][:10]))
    osm_map = {}
    if found["zips"]:
        for z in found["zips"]:
            try:
                m = extract_bundle(z, os.path.join(osm_dir, "bundle"))
                _log("extracted", z, "->", list(m.keys()))
                for c, p in m.items():
                    osm_map.setdefault(c, (p, "OSM_Scenes_ODbL_v1.0.0.zip:%s" % z, os.path.getmtime(z)))
            except Exception as e:
                _log("zip extract failed", z, repr(e)[:200])
    for p in found["osm"]:
        base = os.path.basename(p)
        for city, names in OSM_NAMES.items():
            if base in names or base.lower() in [n.lower() for n in names]:
                osm_map.setdefault(city, (p, "workstation:%s" % p, os.path.getmtime(p)))
    # 3. Overpass fetch for missing cities
    for city in CITY_ORDER:
        if prov.get(city, {}).get("path") and os.path.isfile(prov[city]["path"]):
            _log("OSM cached for", city, prov[city].get("source"))
            continue
        if city in osm_map and os.path.isfile(osm_map[city][0]):
            p, src, mt = osm_map[city]
            prov[city] = {"path": p, "source": src, "extract_date": datetime.datetime.utcfromtimestamp(mt).strftime("%Y-%m-%d"),
                          "format": "osm_xml"}
            continue
        _log("fetching OSM for", city, "from Overpass (tiled)")
        try:
            res = fetch_overpass(city, osm_dir)
            prov[city] = res
            with open(prov_path, "w", encoding="utf-8") as f:
                json.dump(prov, f, indent=1)
        except Exception as e:
            _log("Overpass failed for", city, repr(e)[:300])
    with open(prov_path, "w", encoding="utf-8") as f:
        json.dump(prov, f, indent=1)
    return prov


def _overpass_query(q, timeout=360):
    data = urllib.parse.urlencode({"data": q}).encode()
    last = None
    for round_i in range(2):
        for url in OVERPASS_MIRRORS:
            try:
                req = urllib.request.Request(url, data=data, headers={"User-Agent": "radmap-exp/1.0"})
                with urllib.request.urlopen(req, timeout=timeout) as r:
                    body = r.read().decode("utf-8", "replace")
                j = json.loads(body)
                if "elements" in j:
                    return j, url
                last = RuntimeError("no elements in response")
            except Exception as e:
                last = e
                _log("  mirror failed", url, repr(e)[:120])
                time.sleep(2)
        time.sleep(8)
    raise RuntimeError("all overpass mirrors failed: %r" % (last,))


def _fetch_tile(city, tb, cache, depth=0):
    if os.path.isfile(cache):
        try:
            return json.load(open(cache, encoding="utf-8")).get("elements", [])
        except Exception:
            pass
    q = ('[out:json][timeout:600];(way["building"](%.7f,%.7f,%.7f,%.7f);'
         'relation["building"](%.7f,%.7f,%.7f,%.7f););out tags geom;' % (
             tb[0], tb[1], tb[2], tb[3], tb[0], tb[1], tb[2], tb[3]))
    try:
        j, url = _overpass_query(q)
        els = j.get("elements", [])
        with open(cache, "w", encoding="utf-8") as f:
            json.dump({"elements": els, "mirror": url, "bbox": list(tb),
                       "extract_date": datetime.date.today().isoformat()}, f)
        _log("  tile ok", city, ["%.5f" % x for x in tb], "elements", len(els), url)
        return els
    except Exception as e:
        if depth < 2:
            _log("  tile failed, splitting", city, ["%.5f" % x for x in tb], repr(e)[:120])
            lat0, lon0, lat1, lon1 = tb
            latm = 0.5 * (lat0 + lat1)
            lonm = 0.5 * (lon0 + lon1)
            out = []
            for k, sub in enumerate([(lat0, lon0, latm, lonm), (lat0, lonm, latm, lon1),
                                     (latm, lon0, lat1, lonm), (latm, lonm, lat1, lon1)]):
                cc = cache.replace(".json", "_%d.json" % k)
                out += _fetch_tile(city, sub, cc, depth + 1)
            with open(cache, "w", encoding="utf-8") as f:
                json.dump({"elements": out, "bbox": list(tb), "split": True,
                           "extract_date": datetime.date.today().isoformat()}, f)
            return out
        raise


def fetch_overpass(city, osm_dir, max_span_lat=0.0060, max_span_lon=0.0070):
    c = CITIES[city]
    lat_min, lat_max = c["lat"]
    lon_min, lon_max = c["lon"]
    pad_lat = 0.05 * (lat_max - lat_min)
    pad_lon = 0.05 * (lon_max - lon_min)
    s, n = lat_min - pad_lat, lat_max + pad_lat
    w, e = lon_min - pad_lon, lon_max + pad_lon
    ny = max(1, int(math.ceil((n - s) / max_span_lat)))
    nx = max(1, int(math.ceil((e - w) / max_span_lon)))
    tile_dir = os.path.join(osm_dir, "tiles")
    os.makedirs(tile_dir, exist_ok=True)
    all_el = {}
    meta = []
    for iy in range(ny):
        for ix in range(nx):
            y0 = s + (n - s) * iy / ny
            y1 = s + (n - s) * (iy + 1) / ny
            x0 = w + (e - w) * ix / nx
            x1 = w + (e - w) * (ix + 1) / nx
            ov_lat = 0.0005 * (y1 - y0)
            ov_lon = 0.0005 * (x1 - x0)
            tb = (max(s, y0 - ov_lat), max(w, x0 - ov_lon), min(n, y1 + ov_lat), min(e, x1 + ov_lon))
            cache = os.path.join(tile_dir, "%s_tile_%d_%d.json" % (city, iy, ix))
            els = _fetch_tile(city, tb, cache, 0)
            meta.append([iy, ix, len(els)])
            for el in els:
                key = (el.get("type"), el.get("id"))
                if key not in all_el:
                    all_el[key] = el
    elements = list(all_el.values())
    p = os.path.join(osm_dir, "%s_overpass.json" % city)
    with open(p, "w", encoding="utf-8") as f:
        json.dump({"query": "tiled Overpass building query (see tiles/)", "bbox": [s, w, n, e],
                   "tiles": meta, "extract_date": datetime.date.today().isoformat(),
                   "elements": elements}, f)
    _log("overpass tiled ok", city, "tiles", len(meta), "unique elements", len(elements))
    return {"path": p, "source": "overpass:tiled", "bbox": [s, w, n, e],
            "extract_date": datetime.date.today().isoformat(), "format": "overpass_json",
            "n_tiles": len(meta)}


def _parse_height(tags):
    h = tags.get("height")
    if h is not None:
        m = re.search(r"[-+]?\d*\.?\d+", str(h).replace(",", "."))
        if m:
            try:
                v = float(m.group(0))
                if v > 0:
                    return v
            except Exception:
                pass
    for key in ("building:levels", "levels"):
        if key in tags:
            m = re.search(r"[-+]?\d*\.?\d+", str(tags[key]).replace(",", "."))
            if m:
                try:
                    lv = float(m.group(0))
                    if lv > 0:
                        return lv * 3.0
                except Exception:
                    pass
    return 6.0  # default 2 floors


def load_buildings(path, fmt, city):
    """Return list of dict(rings=[outer, inner...], height=float) in local metres."""
    lat0, lon0 = city_center(city)
    out = []

    def to_xy(ring):
        lat = np.array([p[0] for p in ring], dtype=float)
        lon = np.array([p[1] for p in ring], dtype=float)
        x, y = latlon_to_xy(city, lat, lon)
        return np.stack([x, y], axis=1)

    if fmt == "overpass_json" or path.endswith(".json"):
        j = json.load(open(path, "r", encoding="utf-8"))
        for el in j.get("elements", []):
            tags = el.get("tags", {}) or {}
            if "building" not in tags:
                continue
            h = _parse_height(tags)
            if el.get("type") == "way":
                geom = el.get("geometry") or []
                if len(geom) >= 3:
                    ring = [(p["lat"], p["lon"]) for p in geom if p is not None]
                    if len(ring) >= 3:
                        out.append({"rings": [to_xy(ring)], "height": h})
            elif el.get("type") == "relation":
                outers, inners = [], []
                for mem in el.get("members", []) or []:
                    geom = mem.get("geometry") or []
                    if len(geom) < 3:
                        continue
                    ring = [(p["lat"], p["lon"]) for p in geom if p is not None]
                    if len(ring) < 3:
                        continue
                    if mem.get("role") == "inner":
                        inners.append(to_xy(ring))
                    else:
                        outers.append(to_xy(ring))
                if outers:
                    out.append({"rings": [to_xy([(p["lat"], p["lon"]) for p in (m.get("geometry") or [])])
                                          for m in el.get("members", []) if m.get("role") != "inner" and len(m.get("geometry") or []) >= 3],
                                "height": h, "inners": inners})
                    out[-1]["rings"] = [r for r in out[-1]["rings"] if r is not None and len(r) >= 3]
    else:
        # OSM XML via iterparse
        import xml.etree.ElementTree as ET
        nodes = {}
        ways = []
        rels = []
        for ev, el in ET.iterparse(path, events=("end",)):
            tag = el.tag
            if tag == "node":
                nodes[el.attrib["id"]] = (float(el.attrib["lat"]), float(el.attrib["lon"]))
                el.clear()
            elif tag == "way":
                wid = el.attrib.get("id")
                nds = [c.attrib["ref"] for c in el if c.tag == "nd"]
                tags = {c.attrib["k"]: c.attrib["v"] for c in el if c.tag == "tag"}
                ways.append((wid, nds, tags))
                el.clear()
            elif tag == "relation":
                mems = [(c.attrib.get("type"), c.attrib.get("ref"), c.attrib.get("role", "")) for c in el if c.tag == "member"]
                tags = {c.attrib["k"]: c.attrib["v"] for c in el if c.tag == "tag"}
                rels.append((mems, tags))
                el.clear()
        way_by_id = {}
        for wid, nds, tags in ways:
            way_by_id[wid] = nds
            if "building" in tags and len(nds) >= 3:
                pts = [nodes[r] for r in nds if r in nodes]
                if len(pts) >= 3:
                    out.append({"rings": [to_xy(pts)], "height": _parse_height(tags)})
        for mems, tags in rels:
            if tags.get("type") != "multipolygon" or "building" not in tags:
                continue
            outers, inners = [], []
            for typ, ref, role in mems:
                if typ != "way" or ref not in way_by_id:
                    continue
                pts = [nodes[r] for r in way_by_id[ref] if r in nodes]
                if len(pts) < 3:
                    continue
                if role == "inner":
                    inners.append(to_xy(pts))
                else:
                    outers.append(to_xy(pts))
            if outers:
                out.append({"rings": outers, "inners": inners, "height": _parse_height(tags)})
    return out


def rasterize_heights(buildings, xVec, yVec):
    """H[y,x] = max height among polygons containing cell centre (0 if none)."""
    ny, nx = len(yVec), len(xVec)
    H = np.zeros((ny, nx), dtype=np.float32)
    try:
        from matplotlib.path import Path
        has_path = True
    except Exception:
        has_path = False
    for b in buildings:
        h = float(b.get("height", 6.0))
        if not np.isfinite(h) or h <= 0:
            continue
        for ring in b.get("rings", []):
            ring = np.asarray(ring, dtype=float)
            if ring.shape[0] < 3:
                continue
            xmin, xmax = ring[:, 0].min(), ring[:, 0].max()
            ymin, ymax = ring[:, 1].min(), ring[:, 1].max()
            ix = np.where((xVec >= xmin) & (xVec <= xmax))[0]
            iy = np.where((yVec >= ymin) & (yVec <= ymax))[0]
            if len(ix) == 0 or len(iy) == 0:
                continue
            XX, YY = np.meshgrid(xVec[ix], yVec[iy])
            pts = np.stack([XX.ravel(), YY.ravel()], axis=1)
            if has_path:
                inside = Path(ring).contains_points(pts)
            else:
                inside = _raycast(pts, ring)
            inside = inside.reshape(len(iy), len(ix))
            if "inners" in b:
                for inner in b["inners"]:
                    inner = np.asarray(inner, dtype=float)
                    if inner.shape[0] < 3:
                        continue
                    in2 = Path(inner).contains_points(pts).reshape(len(iy), len(ix))
                    inside &= ~in2
            sub = H[np.ix_(iy, ix)]
            sub[inside] = np.maximum(sub[inside], h)
            H[np.ix_(iy, ix)] = sub
    return H


def _raycast(pts, ring):
    """Even-odd point-in-polygon fallback."""
    x = pts[:, 0][:, None]
    y = pts[:, 1][:, None]
    x1 = ring[:, 0][None, :]
    y1 = ring[:, 1][None, :]
    x2 = np.roll(ring[:, 0], -1)[None, :]
    y2 = np.roll(ring[:, 1], -1)[None, :]
    cond = ((y1 > y) != (y2 > y)) & (x < (x2 - x1) * (y - y1) / (y2 - y1 + 1e-12) + x1)
    return (cond.sum(axis=1) % 2) == 1


def validate_raster(city, H, xVec, yVec, zVec):
    """Compare raster obstacle mask (H > z) with the deposited KBS B0 obstacleMask."""
    out = {"mismatch_frac": None, "n_voxels": None, "case_file": None, "note": ""}
    cases = [c for c in kbs_case_paths() if city in os.path.basename(c) and "_B0_" in os.path.basename(c)]
    if not cases:
        out["note"] = "no B0 KBS case found"
        return out
    case = sorted(cases)[0]
    out["case_file"] = os.path.basename(case)
    try:
        S = load_mat(case)
        cd = S.get("caseData", S)
        d = struct_to_dict(cd)
        obs = None
        for k, v in d.items():
            if "obstacle" in k.lower():
                obs = np.asarray(v)
                out["obstacle_key"] = k
                break
        if obs is None:
            out["note"] = "no obstacleMask field; keys=%s" % list(d.keys())
            return out
        obs = obs.astype(bool)
        out["obstacle_shape"] = list(obs.shape)
        raster_obs = (H[:, :, None] > zVec[None, None, :].astype(np.float32))
        if obs.shape == raster_obs.shape:
            out["mismatch_frac"] = float(np.mean(obs != raster_obs))
            out["n_voxels"] = int(obs.size)
            out["mismatch_building_vs_obs"] = float(np.mean(obs))
        else:
            out["note"] = "shape mismatch raster %s vs obstacle %s" % (list(raster_obs.shape), list(obs.shape))
    except Exception as e:
        out["note"] = "validate error: %r" % (e,)
    return out
