load("render.star", "render")
load("http.star", "http")
load("time.star", "time")
load("schema.star", "schema")
load("cache.star", "cache")
load("encoding/json.star", "json")

BASE_URL = "http://localhost:3000/api/arrivals/"

FONT = "5x8" 
COLOR_STOP_NAME = "#FFFFFF" 
COLOR_LED_AMBER = "#FF8C00" 
COLOR_LED_GREEN = "#00FF00"
COLOR_RR_RED = "#FF0000" 
COLOR_WHITE = "#FFFFFF"

def main(config):
    # 1. Configuration & Cache
    stop_id = config.get("stop_id", "28140")
    route_filter = config.get("route_id", "")
    cache_ttl = int(config.get("cache_ttl", "60"))

    cache_key = "arrivals_%s_%s" % (stop_id, route_filter)
    cached_data = cache.get(cache_key)

    if cached_data != None:
        data = json.decode(cached_data)
    else:
        url = "%s%s" % (BASE_URL, stop_id)
        if route_filter:
            url = "%s?route_id=%s" % (url, route_filter)
        rep = http.get(url)
        if rep.status_code != 200:
            return render.Root(child=render.Box(width=64, height=32, child=render.Text("Err: %d" % rep.status_code)))
        data = rep.json()
        cache.set(cache_key, json.encode(data), ttl_seconds = cache_ttl)

    # 2. Process UI
    stop_name = data.get("stop", {}).get("name", "Unknown Stop")
    arrivals = data.get("arrivals", [])
    
    display_rows = [
        render.Box(
            width=64, height=8, color="#222",
            child=render.Marquee(width=64, child=render.Text(content=stop_name, font=FONT, color=COLOR_STOP_NAME))
        )
    ]

    for arrival in arrivals[:3]:
        route = arrival.get("route_short_name", "??")
        destination = arrival.get("trip_headsign", "Transit")
        
        # --- COLUMN 1: ROUTE (10px) ---
        # Shaved 2px here. A 7px badge still fits perfectly in a 10px box.
        first_char = route[0].upper() if len(route) > 0 else ""
        if "A" <= first_char and first_char <= "Z":
            route_content = render.Box(
                width=7, height=7, color=COLOR_RR_RED,
                child=render.Row(
                    main_align="center", cross_align="center", expanded=True,
                    children=[render.Text(content=first_char, font=FONT, color=COLOR_WHITE)]
                )
            )
        else:
            route_content = render.Text(content=route, font=FONT, color=COLOR_LED_AMBER)

        route_col = render.Box(width=10, height=8, child=route_content)

        # --- COLUMN 2: DESTINATION (32px) ---
        # Locked to exactly 32px
        dest_col = render.Box(
            width=32, height=8,
            child=render.Marquee(
                width=32, 
                child=render.Text(content=destination, font=FONT, color=COLOR_LED_AMBER)
            )
        )

        # --- COLUMN 3: TIME (20px) ---
        # Increased to 20px so that "99m" (15px) or "Due" (15px) have safe padding.
        arrival_ts = arrival.get("arrival_time", {}).get("low", 0)
        now = time.now().unix
        diff_seconds = arrival_ts - now
        minutes_left = int(diff_seconds / 60)
        time_str = "%dm" % minutes_left if minutes_left > 0 else "Due"

        time_col = render.Box(
            width=20, height=8,
            child=render.Row(
                main_align="end", expanded=True,
                children=[render.Text(content=time_str, font=FONT, color=COLOR_LED_GREEN)]
            )
        )

        # Final Pixel Layout: 1 (L Pad) + 10 (Route) + 32 (Dest) + 20 (Time) + 1 (R Pad) = 64
        display_rows.append(
            render.Padding(
                pad=(1, 0, 1, 0),
                child=render.Row(
                    expanded=True,
                    children=[route_col, dest_col, time_col]
                )
            )
        )

    # Fill empty rows
    for _ in range(4 - len(display_rows)):
        display_rows.append(render.Box(width=64, height=8))

    return render.Root(child=render.Column(children=display_rows))

def get_schema():
    return schema.Schema(
        version = "1",
        fields = [
            schema.Text(id="stop_id", name="Stop ID", desc="GTFS Stop ID", icon="bus", default="28140"),
            schema.Text(id="route_id", name="Route Filter", desc="Optional Filter", icon="filter", default=""),
            schema.Dropdown(id="cache_ttl", name="Cache", desc="TTL", icon="clock", default="60", options=[
                schema.Option(display="30s", value="30"),
                schema.Option(display="1m", value="60"),
            ]),
        ],
    )