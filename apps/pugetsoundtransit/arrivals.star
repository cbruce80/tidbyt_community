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

def route_col_width_for(route):
    first_char = route[0].upper() if len(route) > 0 else ""
    if "A" <= first_char and first_char <= "Z":
        return 9  # 7px red badge + 2px right margin
    else:
        num_digits = len(route)
        text_width = num_digits * 6 - 1  # 5x8 font: 5px/char + 1px kern, no trailing
        return text_width + 2  # 1px pad each side

def time_str_for(arrival):
    arrival_ts = arrival.get("arrival_time", {}).get("low", 0)
    now = time.now().unix
    diff_seconds = arrival_ts - now
    minutes_left = int(diff_seconds / 60)
    return "%dm" % minutes_left if minutes_left > 0 else "Due"

def time_col_width_for(time_str):
    num_chars = len(time_str)
    return num_chars * 6 - 1 + 2  # 5x8 font math + 1px pad each side

def make_route_col(route, max_route_width):
    first_char = route[0].upper() if len(route) > 0 else ""
    is_letter = "A" <= first_char and first_char <= "Z"
    if is_letter:
        return render.Box(
            width=max_route_width, height=8,
            child=render.Row(
                main_align="center", expanded=True,
                children=[
                    render.Box(
                        width=7, height=6, color=COLOR_RR_RED,
                        child=render.Row(
                            main_align="center", cross_align="center", expanded=True,
                            children=[render.Text(content=first_char, font=FONT, color=COLOR_WHITE)]
                        )
                    )
                ]
            )
        )
    return render.Box(
        width=max_route_width, height=8,
        child=render.Text(content=route, font=FONT, color=COLOR_LED_AMBER)
    )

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
    arrivals_to_show = arrivals[:3]


    display_rows = [
        render.Box(
            width=64, height=8, color="#222",
            child=render.Marquee(width=64, child=render.Text(content=stop_name, font=FONT, color=COLOR_STOP_NAME))
        )
    ]


    if arrivals_to_show:
        max_route_width = max([route_col_width_for(a.get("route_short_name", "?")) for a in arrivals_to_show])
        max_time_width = max([time_col_width_for(time_str_for(a)) for a in arrivals_to_show])
    else:
        max_route_width = 9
        max_time_width = 13  # "Due" fallback


    dest_col_width = 64 - 1 - max_route_width - max_time_width - 1

    for arrival in arrivals_to_show:
        route = arrival.get("route_short_name", "??")
        destination = arrival.get("trip_headsign", "Transit")

        # --- COLUMN 1: ROUTE ---
        first_char = route[0].upper() if len(route) > 0 else ""
        is_letter = "A" <= first_char and first_char <= "Z"
        
        route_col = make_route_col(route, max_route_width)

        # --- COLUMN 2: DESTINATION ---
        dest_col = render.Box(
            width=dest_col_width, height=8,
            child=render.Marquee(
                width=dest_col_width,
                child=render.Text(content=destination, font=FONT, color=COLOR_LED_AMBER)
            )
        )

        # --- COLUMN 3: TIME ---
        t_str = time_str_for(arrival)

        time_col = render.Box(
            width=max_time_width, height=8,
            child=render.Row(
                main_align="end", expanded=True,
                children=[render.Text(content=t_str, font=FONT, color=COLOR_LED_GREEN)]
            )
        )

        # Final layout: 1(L) + max_route_width + dest_col_width + max_time_width + 1(R) = 64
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