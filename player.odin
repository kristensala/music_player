package main

import "core:unicode/utf16"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sort"
import "core:path/filepath"
import "core:math"
import "core:math/rand"

import og "ogui"
import tl "taglib"
import sdl "vendor:sdl3"
import gl "vendor:OpenGL"
import ma "vendor:miniaudio"

ICON_SIZE :: [2]i64{30,30}

FONT_DATA :: #load("assets/Inter-Medium.ttf")

PLAY_ICON :: #load("assets/play.png")
PAUSE_ICON :: #load("assets/pause.png")
SHUFFLE_ICON :: #load("assets/shuffle.png")
SHUFFLE_ACTIVE_ICON :: #load("assets/shuffle-active.png")
REPEAT_ICON :: #load("assets/repeat.png")
REPEAT_QUEUE_ICON :: #load("assets/repeat-queue.png")
REPEAT_ONE_ICON :: #load("assets/repeat-one.png")
FORWARD_ICON :: #load("assets/forward-step.png")
BACKWARD_ICON :: #load("assets/backward-step.png")
ANGLE_RIGHT_ICON :: #load("assets/angle-right.png")

WINDOW_CLOSE_ICON :: #load("assets/xmark.png")
WINDOW_MAXIMIZE_ICON :: #load("assets/window-maximize.png")
WINDOW_MINIMIZE_ICON :: #load("assets/window-minimize.png")

Album_Idx :: i32

ALBUM_COVER_CACHE_CAP :: 30
ALBUM_COVER_ART_SIZE :: 200

SIDE_PANEL_PADDING_LEFT :: 10
SIDE_PANEL_WIDTH :: 300
FOOTER_HEIGHT :: 30
HEADER_HEIGHT :: 30
PLAYER_CONTROLS_HEIGHT :: 130
COMMAND_PALETTE_WIDTH :: 700
CURRENTLY_PLAYING_BOUNDS_HEIGHT :: 100

LIST_VIEW_ROW_HEIGHT :: 27
LIST_VIEW_ITEM_PADDING_LEFT :: ALBUM_COVER_ART_SIZE + 30

// Colors
DARK_GRAY :: og.Color{ 29, 29, 29, 1 }
LESS_DARK_GRAY :: og.Color{ 50, 50, 50, 1 }
BG_COLOR :: DARK_GRAY
ACCENT_COLOR :: og.Color{229,148,0, 1}
LIGHT_GRAY :: og.Color{ 100, 100, 100, 1 }
TEXT_COLOR :: og.Color{ 200, 200, 200, 1}

EXPAND_ARTIST_BTN_SIZE :: 20

Track :: struct {
    title: string,
    artist: string,
    album_artist: string,
    album_title: string,
    album_idx: i32,
    file_path: string,
    file_name: string,
}

Audio_State :: enum {
    Stopped,
    Paused,
    Playing
}

Album :: struct {
    title: string,
    title_length_px: f32,

    artist: string,
    cover_art_path: string,
    cover_art_cache_entry_idx: i32,
    tracks: [dynamic]^Track,
}

Context_Menu :: struct {
    bounds: og.Rect,
    is_open: bool,
    track: ^Track,
}

Command_Palette :: struct {
    bounds: og.Rect,
    is_open: bool,
}

Button :: struct {
    bounds: og.Rect,
    text: og.Text,
    is_active: bool
}

Window_Header :: struct {
    bounds: og.Rect,

    library_button: Button,
    playlist_button: Button,
}

Sidebar :: struct {
    bounds: og.Rect,
    // Invisible bounds to detect when the
    // mouse is over the line to resize the side panel
    resize_trigger_bounds: og.Rect,
    hovering_resize_trigger: bool,

    artist_list_view: og.Rect, // TODO: impl
    playlist_list_view: og.Rect, // TODO: impl
}

Column :: struct {
    bounds: og.Rect,
    label: string,
}

Resizeable_Element :: union {
    ^Sidebar,
    ^Column
}

Row_Type :: enum {
    Dummy,  // Empty row to fill the space in a list view and keep rows the same height
    Album,
    Track,
}

Row :: struct {
    type: Row_Type,
    track: ^Track,
    album_idx: Album_Idx,

    /* Every row has a fixed position in list view */
    pos_y: i32,
    bounds: og.Rect,
}

Playback_Mode :: enum {
    Normal,
    Repeat_Queue,
    Repeat_One,
}

// TODO
Theme :: struct {
    name: string,
    bg_color: og.Color,
    text_color: og.Color,
    header_color: og.Color,
    footer_color: og.Color,
    accent_color: og.Color
}

List_View :: struct {
    bounds: og.Rect,
    content_height: i32,

    scroll_offset_idx: i32,
    scroll_offset_in_px: i32,

    album_column: Column,
    track_title_column: Column,
    artist_column: Column,

    rebuild_rows: bool,
    data: [dynamic]Row,

    hovered_row_idx: Maybe(i32),
    selected_row_idx: i32
}

Artist_List_Item :: struct {
    bounds: og.Rect,
    text_pos_y: f32,

    artist_name: string,
    artist_albums: [dynamic]^Album,
    album_count: i32,

    display_text: [50]u8,            // "{artist_name} ({album_count})"

    expand_btn: og.Rect,
    expanded: bool,

    hovered_row_idx: i32,
}

// TODO: use this instead
Interactive_Element :: enum {
    Shuffle_Btn,
    Prev_Track_Btn,
    Play_Pause_Btn,
    Next_Track_Btn,
    Repeat_Btn,
    ProgressBar
}

// TODO: replace with Interactive_Element
Player_Control_Btn :: enum {
    Shuffle,
    Prev,
    Play_Pause,
    Next,
    Repeat,
    ProgressBar
}

Player_Controls_Panel :: struct {
    bounds: og.Rect,
    currently_playing_bounds: og.Rect,
    progress_bar: og.Rect,
    
    hovering_button: Maybe(Player_Control_Btn),

    play_pause_btn: og.Rect,
    next_track_btn: og.Rect,
    previous_track_btn: og.Rect,
    shuffle_btn: og.Rect,
    repeat_btn: og.Rect,
}

Asset :: struct {
    play_icon_texture: og.Texture,
    pause_icon_texture: og.Texture,
    shuffle_icon_texture: og.Texture,
    shuffle_active_icon_texture: og.Texture,
    repeat_icon_texture: og.Texture,
    repeat_queue_icon_texture: og.Texture,
    repeat_one_icon_texture: og.Texture,
    forward_icon_texture: og.Texture,
    backward_icon_texture: og.Texture,
    angle_right_icon_texture: og.Texture,

    window_close_icon_texture: og.Texture,
    window_maximize_icon_texture: og.Texture,
    window_minimize_icon_texture: og.Texture,
}

Album_Art_Cache :: struct {
    entries  : [ALBUM_COVER_CACHE_CAP]^Album_Art_Cache_Entry,
    count    : i32, // cache count
}

Album_Art_Cache_Entry :: struct {
    texture      : og.Texture,
    album_idx    : i32,
    frame        : u64 // last frame it was rendered
}

App_State :: struct {
    running: bool,
    current_frame_rendered: u64,

    window_width: i32,
    window_height: i32,

    audio_state: Audio_State,
    playback_mode: Playback_Mode,
    asset: Asset,
    cursor: ^sdl.Cursor,

    font_size: f32,
    default_font: og.Font,
    //fonts: map[i32]og.Font

    library_path: string,

    // Gui
    current_resizing_element: Resizeable_Element,
    command_palette: Command_Palette,
    window_header: Window_Header,
    sidebar: Sidebar,
    list_view: List_View,
    player_controls_panel: Player_Controls_Panel,
    footer: og.Rect,
    context_menu: Context_Menu,

    /* Built on startup; After that do not modify */
    tracks: [dynamic]Track,
    albums: [dynamic]Album,

    artists: [dynamic]Artist_List_Item,

    // Track queue
    rebuild_track_queue: bool,
    track_queue: [dynamic]^Track,
    is_track_queue_shuffeled: bool,
    current_position_in_track_queue : Maybe(i32),

    currently_playing_track: ^Track,

    // Filters
    selected_artist_idx: i32,
    selected_album_idx: Maybe(i32),

    // Album art cache
    album_art_cache: Album_Art_Cache,
    album_art_load_queue: [dynamic]Album_Idx, // ref album idx

    // Audio
    ma_engine: ma.engine,
    ma_sound: ^ma.sound,
    ma_sound_length_in_seconds: f32,
}

s: ^App_State

main :: proc() {
    window, ok := og.init({.VIDEO},
        "MusicPlayerV2",
        2000,
        1500,
        {.RESIZABLE, .BORDERLESS})

    ensure(ok)
    defer og.unload()

    og.set_fps(60)

    s = new(App_State)
    s.font_size = 15
    s.playback_mode = .Normal
    s.audio_state = .Stopped
    s.library_path = "/home/salakris/Music"
    //s.library_path = "D:\\Music"

    gl.Enable(gl.SCISSOR_TEST);

    s.default_font, ok = og.load_font_from_memory(FONT_DATA, s.font_size);
    if !ok do panic("Failed to load default font")
    defer og.unload_font(&s.default_font)

    // Disable vsync
    set := sdl.GL_SetSwapInterval(0)
    if !set do fmt.eprintln("Set swap interval failed: ", sdl.GetError())

    if ok := sdl.SetWindowHitTest(window, window_hit_test, nil); !ok {
        fmt.eprintln("Failed to set window hit test: ", sdl.GetError())
        return
    }

    if ok := sdl.StartTextInput(window); !ok {
        fmt.eprintln("Failed to start text input: ", sdl.GetError())
        return
    }

    /*ew_resize_cursor := sdl.CreateSystemCursor(.EW_RESIZE)
    defer sdl.DestroyCursor(ew_resize_cursor)*/
    s.window_width, s.window_height = og.update_projection()

    load_assets()
    init_library()

    layout_create_static()
    layout_compute(true, .FIRST)

    build_track_list_view_rows(true)
    build_track_queue()

    // init audio engine
    engine_init_result := ma.engine_init(nil, &s.ma_engine)
    if engine_init_result != .SUCCESS {
        //log.errorf("Could not init Mini audio engine: %v", engine_init_result)
        fmt.eprintfln("Could not init Mini audio engine: %v", engine_init_result)
        ma.engine_uninit(&s.ma_engine)
        return
    }
    defer ma.engine_uninit(&s.ma_engine)

    s.running = true
    main_loop: for s.running {
        start_ns := sdl.GetTicksNS()

        event: sdl.Event
        for sdl.PollEvent(&event) {
            #partial switch event.type {
            case .QUIT:
                s.running = false
                break
            case .WINDOW_FOCUS_LOST:
                og.set_fps(30)
                break
            case .WINDOW_MINIMIZED:
                og.set_fps(1)
                break
            case .WINDOW_FOCUS_GAINED:
                og.set_fps(60)
                break
            case .WINDOW_RESIZED:
            case .WINDOW_PIXEL_SIZE_CHANGED:
                w, h := og.update_projection()
                s.window_width = w
                s.window_height = h

                layout_compute(false, event.type)
                break
            case:
                handle_input_events(event)
            }
        }

        update()

        gl.ClearColor(BG_COLOR.r/255, BG_COLOR.g/255, BG_COLOR.b/255, 1)
        gl.Clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT)

        draw()

        og.swap_window(window, start_ns)
        free_all(context.temp_allocator)
    }

    shutdown()
}

@(private = "file")
init_library :: proc() {
    scan_library_path(s.library_path)
    create_albums()
    create_artist_list_items()
}

update :: proc() {
    s.current_frame_rendered += 1

    invalidate_cache()
    process_album_art_queue()

    if s.list_view.rebuild_rows {
        build_track_list_view_rows(true)
        s.list_view.rebuild_rows = false
    }

    if s.rebuild_track_queue {
        build_track_queue()
        s.rebuild_track_queue = false
    }

    if ma.sound_at_end(s.ma_sound) {
        if s.playback_mode == .Normal || s.playback_mode == .Repeat_Queue {
            play_next_track_in_queue()
        } else if s.playback_mode == .Repeat_One {
            player_repeat_one()
        }
    }
}

@(private = "file")
load_assets :: proc() {
    texture, texture_loaded := og.load_texture_from_memory(raw_data(PLAY_ICON), i32(len(PLAY_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.play_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(PAUSE_ICON), i32(len(PAUSE_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.pause_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(SHUFFLE_ICON), i32(len(SHUFFLE_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.shuffle_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(REPEAT_ICON), i32(len(REPEAT_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.repeat_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(BACKWARD_ICON), i32(len(BACKWARD_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.backward_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(FORWARD_ICON), i32(len(FORWARD_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.forward_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(SHUFFLE_ACTIVE_ICON), i32(len(SHUFFLE_ACTIVE_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.shuffle_active_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(REPEAT_QUEUE_ICON), i32(len(REPEAT_QUEUE_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.repeat_queue_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(REPEAT_ONE_ICON), i32(len(REPEAT_ONE_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.repeat_one_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(ANGLE_RIGHT_ICON), i32(len(ANGLE_RIGHT_ICON)), {20, 20})
    assert(texture_loaded)
    s.asset.angle_right_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(WINDOW_CLOSE_ICON), i32(len(WINDOW_CLOSE_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.window_close_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(WINDOW_MAXIMIZE_ICON), i32(len(WINDOW_MAXIMIZE_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.window_maximize_icon_texture = texture

    texture, texture_loaded = og.load_texture_from_memory(raw_data(WINDOW_MINIMIZE_ICON), i32(len(WINDOW_MINIMIZE_ICON)), ICON_SIZE)
    assert(texture_loaded)
    s.asset.window_minimize_icon_texture = texture
}

@(private = "file")
window_hit_test :: proc "c" (win: ^sdl.Window, p: ^sdl.Point, data: rawptr) -> sdl.HitTestResult {
    edge :: 8
    w, h: i32
    if !sdl.GetWindowSizeInPixels(win, &w, &h) do return .NORMAL

    left   := p.x < edge
    right  := p.x >= w - edge
    top    := p.y < edge
    bottom := p.y >= h - edge

    // 30 header heigth
    // @TODO: 400 MAGIC NR
    if p.y < 30 && p.x > 250 do return .DRAGGABLE

    if top && left     do return .RESIZE_TOPLEFT
    if top && right    do return .RESIZE_TOPRIGHT
    if bottom && left  do return .RESIZE_BOTTOMLEFT
    if bottom && right do return .RESIZE_BOTTOMRIGHT

    if left   do return .RESIZE_LEFT
    if right  do return .RESIZE_RIGHT
    if top    do return .RESIZE_TOP
    if bottom do return .RESIZE_BOTTOM

    return .NORMAL
}

// Do not rebuild the whole list, just update row positions
recalculate_list_view_row_positions :: proc() {
    for &r in s.list_view.data {
        if r.type == .Album {
            r.bounds.x = list_view_album_row_x()
            r.bounds.w = f32(s.window_width) - r.bounds.x
        }

        if r.type == .Track {
            r.bounds.x = list_view_track_row_x()
            r.bounds.w = f32(s.window_width) - r.bounds.x
        }
    }
}

list_view_album_row_x :: proc() -> f32 {
    return s.sidebar.bounds.x + s.sidebar.bounds.w + 2
}

list_view_track_row_x :: proc() -> f32 {
    return list_view_album_row_x() + LIST_VIEW_ITEM_PADDING_LEFT
}

// Build once and later just update the row positions
// Only rebuild when filters are applied or removed
build_track_list_view_rows :: proc(reset_scroll: bool = false) {
    fmt.println("building rows")
    clear(&s.list_view.data)

    // reset scroll
    if reset_scroll {
        s.list_view.scroll_offset_idx = 0
        s.list_view.scroll_offset_in_px = 0
    }

    pos_x := list_view_album_row_x()
    pos_y := s.list_view.bounds.y

    selected_artist := s.artists[s.selected_artist_idx]

    for &a, a_idx in s.albums {
        if s.selected_artist_idx > 0 && selected_artist.artist_name != a.artist {
            continue
        }

        row := Row{
            type = .Album,
            album_idx = i32(a_idx),
            bounds = og.Rect{
                pos_x,
                f32(pos_y),
                f32(s.window_width) - pos_x,
                LIST_VIEW_ROW_HEIGHT
            }
        }
        append(&s.list_view.data, row)
        pos_y += LIST_VIEW_ROW_HEIGHT

        start_y := pos_y

        track_pos_x := list_view_track_row_x()
        for t, t_idx in a.tracks {
            row := Row{
                type = .Track,
                track = t,
                bounds = og.Rect{
                    track_pos_x,
                    f32(pos_y),
                    f32(s.window_width) - track_pos_x,
                    LIST_VIEW_ROW_HEIGHT
                }
            }

            append(&s.list_view.data, row)
            pos_y += LIST_VIEW_ROW_HEIGHT
        }

        // @note: Album cover size is 200x200
        // If album does not have enough tracks to fill the 200px on y-axis
        // then add dummy rows to fill the empty space
        album_height := pos_y - start_y
        if album_height >= ALBUM_COVER_ART_SIZE {
            continue
        }

        diff := ALBUM_COVER_ART_SIZE - album_height
        dummy_row_count := math.ceil(f32(diff / LIST_VIEW_ROW_HEIGHT))

        for _ in 0..<i32(dummy_row_count) {
            dummy_row := Row{
                type = .Dummy,
                bounds = og.Rect{
                    track_pos_x,
                    f32(pos_y),
                    f32(s.window_width) - pos_x,
                    LIST_VIEW_ROW_HEIGHT
                }
            }
            append(&s.list_view.data, dummy_row)
            pos_y += LIST_VIEW_ROW_HEIGHT
        }
    }

    s.list_view.content_height = i32(pos_y)
    fmt.println("rows built; Content height: ", pos_y)
}

@(private = "file")
scan_library_path :: proc(current_working_dir: string) {
    data, err := os.read_directory_by_path(current_working_dir, 0, context.allocator)
    if err != nil {
        //log.errorf("Could not read the dir: %v; Current working dir: %s", err, current_working_dir)
        return
    }
    defer delete(data)

    sort.quick_sort_proc(data[:], proc(a, b: os.File_Info) -> int {
        x, err_x := strings.to_lower(a.name, context.temp_allocator)
        y, err_y := strings.to_lower(b.name, context.temp_allocator)

        if x < y do return -1
        if x > y do return 1
        return 0
    })

    for d in data {
        if d.type == .Directory {
            scan_library_path(d.fullpath)
        } else if d.type == .Regular {
            if filepath.ext(d.fullpath) == ".mp3" || filepath.ext(d.fullpath) == ".flac" || filepath.ext(d.fullpath) == ".wav" {
                track, err := create_track(d.name, d.fullpath)
                if err != nil {
                    //log.errorf("Could not create a track; path: %s; Err: %v", d.fullpath, err)
                    continue
                }
                append(&s.tracks, track)
            }
        }
    }
}

@(private = "file")
create_track :: proc(file_name: string, file_path: string) -> (Track, tl.Error) {
    tag, tl_error := tl.get_tag(file_path)
    if tl_error != nil {
        //log.errorf("Failed to read %s metadata; Err: %v", file_path, tl_error)
        return {}, tl_error
    }
    defer tl.tag_destroy(&tag)

    title := tag.title
    if len(title) == 0 {
        title = file_name
    }

    track := Track{
        title = strings.clone(title),
        artist = strings.clone(tag.artist),
        album_artist = strings.clone(tag.album_artist),
        album_title = strings.clone(tag.album),
        file_name = strings.clone(file_name),
        file_path = strings.clone(file_path)
    }

    return track, nil
}

create_artist_list_items :: proc(){
    tmp_artists: map[string]i32
    defer delete(tmp_artists)

    pos_y : f32 = s.sidebar.bounds.y + HEADER_HEIGHT + 10

    // Show all option
    item_bounds := og.Rect{5, pos_y, f32(s.window_width), LIST_VIEW_ROW_HEIGHT}
    show_all_item := Artist_List_Item{
        expand_btn = og.Rect{SIDE_PANEL_PADDING_LEFT, pos_y, EXPAND_ARTIST_BTN_SIZE, EXPAND_ARTIST_BTN_SIZE},
        bounds = item_bounds,
        text_pos_y = center_text_y(item_bounds),
        artist_name = "All albums",
        album_count = i32(len(s.albums))
    }
    append(&s.artists, show_all_item)
    pos_y += LIST_VIEW_ROW_HEIGHT

    for &album in s.albums {
        artist_idx, exists := tmp_artists[album.artist]
        if exists {
            artist := &s.artists[artist_idx]
            artist.album_count += 1 
            append(&artist.artist_albums, &album)
        } else {
            item_bounds = og.Rect{5, pos_y, f32(s.window_width), LIST_VIEW_ROW_HEIGHT}

            new_item := Artist_List_Item{
                expand_btn = og.Rect{SIDE_PANEL_PADDING_LEFT, pos_y, EXPAND_ARTIST_BTN_SIZE, EXPAND_ARTIST_BTN_SIZE},
                bounds = item_bounds,
                text_pos_y = center_text_y(item_bounds),
                artist_name = album.artist,
                album_count = 1
            }

            append(&new_item.artist_albums, &album)

            idx := i32(len(s.artists))
            tmp_artists[album.artist] = idx

            append(&s.artists, new_item)
            pos_y += LIST_VIEW_ROW_HEIGHT
        }
    }
}

@(private = "file")
create_albums :: proc() {
    tmp_album_map : map[string]i32
    defer delete(tmp_album_map)

    for &track, it_idx in s.tracks {
        dir := filepath.dir(string(track.file_path))
        album_identifier := fmt.aprintf("%s_%s", dir, track.album_title, context.temp_allocator)

        album_idx, album_exists := tmp_album_map[album_identifier]
        if !album_exists {
            album_idx = i32(len(s.albums))
            album_cover, ok := find_album_cover(dir)
            if !ok {
                fmt.println("Could not find album cover")
            }

            artist := len(track.album_artist) > 0 ? track.album_artist : track.artist
            album := Album{
                title = track.album_title,
                title_length_px = og.measure_text(&s.default_font, track.album_title),
                artist = artist,
                cover_art_path = strings.clone(album_cover),
                cover_art_cache_entry_idx = -1
            }
            tmp_album_map[album_identifier] = album_idx
            append(&s.albums, album)
        }
        
        album := &s.albums[album_idx]
        append(&album.tracks, &track)
        track.album_idx = album_idx
    }

    for a in s.albums {
        sort.quick_sort_proc(a.tracks[:], proc(a, b: ^Track) -> int {
            x, err_x := strings.to_lower(string(a.file_name), context.temp_allocator)
            y, err_y := strings.to_lower(string(b.file_name), context.temp_allocator)

            if x < y do return -1
            if x > y do return 1
            return 0
        })
    }
}

shutdown :: proc() {
    og.destroy_texture(&s.asset.play_icon_texture)
    og.destroy_texture(&s.asset.pause_icon_texture)
    og.destroy_texture(&s.asset.forward_icon_texture)
    og.destroy_texture(&s.asset.backward_icon_texture)
    og.destroy_texture(&s.asset.shuffle_icon_texture)
    og.destroy_texture(&s.asset.shuffle_active_icon_texture)
    og.destroy_texture(&s.asset.repeat_icon_texture)
    og.destroy_texture(&s.asset.repeat_queue_icon_texture)
    og.destroy_texture(&s.asset.repeat_one_icon_texture)
    og.destroy_texture(&s.asset.angle_right_icon_texture)

    og.destroy_texture(&s.asset.window_close_icon_texture)
    og.destroy_texture(&s.asset.window_maximize_icon_texture)
    og.destroy_texture(&s.asset.window_minimize_icon_texture)

    for e in s.album_art_cache.entries {
        if e == nil do continue
        og.destroy_texture(&e.texture)
    }
    delete(s.album_art_load_queue)

    if len(s.tracks) > 0 {
        delete(s.list_view.data)

        for a in s.artists {
            delete(a.artist_albums)
        }

        for a in s.albums {
            delete(a.cover_art_path)
            delete(a.tracks)
        }
        delete(s.albums)

        for t in s.tracks {
            delete(t.title)
            delete(t.artist)
            delete(t.album_artist)
            delete(t.album_title)
            delete(t.file_path)
            delete(t.file_name)
        }
        delete(s.tracks)
    }

    free(s)
}

// Queue is build based on rows. Make sure rows are built before `build_track_list_view_rows`
build_track_queue :: proc() {
    clear(&s.track_queue)

    for &row, row_idx in s.list_view.data {
        if row.type == .Track {
            append(&s.track_queue, row.track)
        }
    }

    if s.is_track_queue_shuffeled {
        shuffle_queue()
    }

    find_and_set_current_position_in_queue()
}

shuffle_queue :: proc() {
    if len(s.track_queue) == 0 do return

    for i := len(s.track_queue) - 1; i >= 1; i -= 1 {
        j := rand.int31_max(i32(len(s.track_queue)))

        // Currently playing track should be at the beginning of the queue when shuffled
        // to avoid a situation where after shuffleing the currently playing track is at the end of the queue.
        // Shuffle should always play the shuffled queue from the top
        if s.currently_playing_track != nil && s.track_queue[i].file_path == s.currently_playing_track.file_path {
            s.track_queue[0], s.track_queue[i] = s.track_queue[i], s.track_queue[0] 
        } else if s.currently_playing_track != nil && s.track_queue[j].file_path == s.currently_playing_track.file_path {
            s.track_queue[0], s.track_queue[j] = s.track_queue[j], s.track_queue[0]
        } else {
            s.track_queue[i], s.track_queue[j] = s.track_queue[j], s.track_queue[i]
        }
    }
}

play_next_track_in_queue :: proc() -> bool {
    next_track, ok := get_next_track_in_queue()
    if !ok {
        reset_playback()
        return false
    }
    ok = play_selected_track(next_track)
    return ok
}

find_and_set_current_position_in_queue :: proc() -> bool {
    if len(s.track_queue) == 0 do return false
    //assert(len(s.track_queue) > 0)

    if s.currently_playing_track == nil {
        return false
    }

    for track, i in s.track_queue {
        if s.currently_playing_track.file_path == track.file_path {
            s.current_position_in_track_queue = i32(i)
            return true
        }
    }

    return false
}

player_repeat_one :: proc() {
    res := ma.sound_seek_to_pcm_frame(s.ma_sound, 0)
    if res != .SUCCESS {
        //log.errorf("Could not seek sound to 0 pcm frame: %v", res)
        reset_playback()
        return
    }

    sound_start_result := ma.sound_start(s.ma_sound)
    if sound_start_result != .SUCCESS {
        //log.errorf("Failed to start the sound: %v", sound_start_result)
        reset_playback()
        return
    }
}

get_next_track_in_queue :: proc() -> (track: ^Track, ok: bool) {
    if ok = find_and_set_current_position_in_queue(); !ok {
        return nil, false
    }

    idx, has_value := s.current_position_in_track_queue.?
    assert(has_value)

    is_last := i32(len(s.track_queue) - 1) == idx
    if is_last && s.playback_mode == .Normal {
        return nil, false
    }

    next_idx : i32 = 0
    if is_last && s.playback_mode == .Repeat_Queue {
        s.current_position_in_track_queue = next_idx
    } else {
        next_idx = idx + 1
        s.current_position_in_track_queue = next_idx
    }

    track = s.track_queue[next_idx]
    assert(track != nil)

    return track, true
}

// Get row.bounds.y when scroll offset is applied
get_list_view_row_actual_y :: proc(row: Row) -> f32 {
    return row.bounds.y - f32(s.list_view.scroll_offset_in_px)
}

get_artist_under_cursor :: proc(point: sdl.FPoint) -> (idx: i32, selected: bool, expand: bool) {
    list := s.artists

    for item, i in list {
        if sdl.PointInRectFloat(point, item.expand_btn) {
            return i32(i), false, true
        }

        if sdl.PointInRectFloat(point, item.bounds) {
            return i32(i), true, false
        }

    }

    return -1, false, false
}

// Return row index
get_row_under_cursor :: proc(point: sdl.FPoint) -> (idx: i32, ok: bool) {
    row_idx : i32 = -1

    for row, i in s.list_view.data[s.list_view.scroll_offset_idx:] {
        actual_y := get_list_view_row_actual_y(row)
        if actual_y > s.list_view.bounds.h do break // rows not visible anymore

        if sdl.PointInRectFloat(point, {row.bounds.x, actual_y, row.bounds.w, row.bounds.h}) && row.type == .Track {
            row_idx = i32(i)
            return row_idx, true
        }

    }

    return row_idx, false
}

// Pre measure width of the text and size the button based on that
// Create once and position during draw calls
create_header_button :: proc(label: string, is_active: bool = false) -> Button {
    text := og.create_text(&s.default_font, label)

    padding_horiz :: 20
    padding_vert :: 2

    btn := Button{
        text = text,
        is_active = is_active,
        bounds = og.Rect{
            0, 0, 2*padding_horiz + text.width, 2*padding_vert + text.height
        }
    }

    return btn
}

// Create elements which's size does not change ever
layout_create_static :: proc() {
    s.window_header.library_button = create_header_button("Library", true)
    s.window_header.playlist_button = create_header_button("Playlists")
}

// Resize or reposition elements based on window size
layout_compute :: proc(is_init: bool = false, event_type: sdl.EventType) {
    // Compute command palette position and size
    {
        cp_height := 0.75 * f32(s.window_height) // 85% of the window height
        pos_x := f32(s.window_width/2) - COMMAND_PALETTE_WIDTH/2
        pos_y := f32(s.window_height/2) - cp_height/2
        s.command_palette.bounds = og.Rect{pos_x, pos_y, COMMAND_PALETTE_WIDTH, cp_height}
    }

    s.window_header.bounds = og.Rect{0, 0, f32(s.window_width), HEADER_HEIGHT}
    s.footer = og.Rect{0, f32(s.window_height - FOOTER_HEIGHT), f32(s.window_width), f32(FOOTER_HEIGHT)}

    // Compute player controls panel
    {
        s.player_controls_panel.bounds = og.Rect{
            0,
            f32(s.window_height - PLAYER_CONTROLS_HEIGHT) - s.footer.h,
            f32(s.window_width),
            f32(PLAYER_CONTROLS_HEIGHT)
        }

        progress_bar_w := f32(s.window_width) * 0.5
        s.player_controls_panel.progress_bar = og.Rect{
            s.player_controls_panel.bounds.x + (progress_bar_w / 2),
            s.player_controls_panel.bounds.y + 80,
            progress_bar_w,
            3
        }

        pos_y := s.player_controls_panel.bounds.y + ((s.player_controls_panel.bounds.h / 2) - (CURRENTLY_PLAYING_BOUNDS_HEIGHT/2))
        s.player_controls_panel.currently_playing_bounds = og.Rect{
            SIDE_PANEL_PADDING_LEFT, 
            pos_y,
            s.player_controls_panel.progress_bar.x - SIDE_PANEL_PADDING_LEFT - 50,
            CURRENTLY_PLAYING_BOUNDS_HEIGHT
        }
    }

    // Compute sidebar
    {
        sidebar_w := is_init ? SIDE_PANEL_WIDTH : s.sidebar.bounds.w
        s.sidebar.bounds = og.Rect{
            0,
            s.window_header.bounds.h,
            f32(sidebar_w),
            f32(s.player_controls_panel.bounds.y) - s.window_header.bounds.h
        }

        s.sidebar.resize_trigger_bounds = og.Rect{
            s.sidebar.bounds.w - 10,
            s.sidebar.bounds.y,
            20,
            s.sidebar.bounds.h
        }
    }

    // Compute track list view
    {
        s.list_view.bounds = og.Rect{
            s.sidebar.bounds.x + s.sidebar.bounds.w,
            s.window_header.bounds.h,
            f32(s.window_width) - s.sidebar.bounds.w,
            f32(s.player_controls_panel.bounds.y) - s.window_header.bounds.h
        }

        if !is_init {
            recalculate_list_view_row_positions()
            //build_track_list_view_rows()
        }

    }
}

// @todo: instead of panic load the default cover and log the error
@(private = "file")
find_album_cover :: proc(dir: string) -> (string, bool) {
    if cover_path, err := filepath.join({dir, "cover.jpg"}, context.temp_allocator); err == nil {
        if os.exists(cover_path) do return cover_path, true
    }

    if jpeg_path, err := filepath.join({dir, "cover.jpeg"}, context.temp_allocator); err == nil {
        if os.exists(jpeg_path) do return jpeg_path, true
    }

    if png_path, err := filepath.join({dir, "cover.png"}, context.temp_allocator); err == nil {
        if os.exists(png_path) do return png_path, true
    }

    return "", false
}

@(private = "file")
oldest_cover_art_cache_entry :: proc() -> (cache_entry_idx: i32, cache_entry: ^Album_Art_Cache_Entry) {
    smallest_frame_count : u64
    entry_idx: i32
    e : ^Album_Art_Cache_Entry

    for entry, idx in s.album_art_cache.entries {
        if idx == 0 {
            smallest_frame_count = entry.frame
            entry_idx = i32(idx)
            e = entry
            continue
        }

        if entry.frame < smallest_frame_count {
            smallest_frame_count = entry.frame
            entry_idx = i32(idx)
            e = entry
        }
    }

    return entry_idx, e
}

// Add album cover art into queue
// Maybe use sdl.PushEvent
@(private = "file")
request_cover_load :: proc(queue: ^[dynamic]Album_Idx, album_idx: i32) {
    if len(queue) == ALBUM_COVER_CACHE_CAP do return

    is_in_queue := false
    for item in queue {
        if item == album_idx {
            is_in_queue = true
            return
        }
    }
    if is_in_queue do return
    append(queue, album_idx)
}

// Consumes the album art queue
// If cache is full, gets the oldest cache entry and replaces with the one in queue
@(private = "file")
process_album_art_queue :: proc() {
    for album_idx, idx in s.album_art_load_queue {
        album := &s.albums[album_idx]

        if len(album.cover_art_path) > 0 {
            // cache is full
            if s.album_art_cache.count >= ALBUM_COVER_CACHE_CAP {
                cache_entry_idx, oldest_cache_entry := oldest_cover_art_cache_entry()

                cache_entry_album := &s.albums[oldest_cache_entry.album_idx]
                cache_entry_album.cover_art_cache_entry_idx = -1

                og.destroy_texture(&oldest_cache_entry.texture)

                s.album_art_cache.entries[cache_entry_idx] = nil
                s.album_art_cache.count -= 1
                free(oldest_cache_entry)

                texture, ok := og.load_texture(album.cover_art_path, {ALBUM_COVER_ART_SIZE, ALBUM_COVER_ART_SIZE})

                new_cache_entry := new(Album_Art_Cache_Entry)
                new_cache_entry.album_idx = album_idx
                new_cache_entry.texture = texture
                new_cache_entry.frame = s.current_frame_rendered

                s.album_art_cache.entries[cache_entry_idx] = new_cache_entry
                album.cover_art_cache_entry_idx = cache_entry_idx
                s.album_art_cache.count += 1
            } else {
                texture, ok := og.load_texture(album.cover_art_path, {ALBUM_COVER_ART_SIZE, ALBUM_COVER_ART_SIZE})
                if !ok {
                    fmt.println("failed to load texture: ", album_idx)
                    continue
                }

                idx := -1
                for e, i in s.album_art_cache.entries {
                    // look for the first empty entry
                    if e == nil {
                        idx = i
                    }
                }
                if idx >= 0 {
                    new_cache_entry := new(Album_Art_Cache_Entry)
                    new_cache_entry.album_idx = album_idx
                    new_cache_entry.texture = texture
                    new_cache_entry.frame = s.current_frame_rendered

                    s.album_art_cache.entries[idx] = new_cache_entry
                    s.album_art_cache.count += 1
                    album.cover_art_cache_entry_idx = i32(idx)
                }
            }
        }
    }

    clear(&s.album_art_load_queue)
}

// Remove stale cache entries
// If entry has not been accessed in the last 1000 frame, remove it
@(private = "file")
invalidate_cache :: proc() {
    stale_frame_count :: 1000

    entries_to_remove: [dynamic]i32
    defer delete(entries_to_remove)

    for entry, entry_idx in s.album_art_cache.entries {
        if entry == nil do continue

        // entry has not been accessed for the last 1000 frames
        // remove from cache
        if s.current_frame_rendered - entry.frame > stale_frame_count {
            append(&entries_to_remove, i32(entry_idx))
        }
    }

    for entry_idx_to_remove in entries_to_remove {
        cache_entry := s.album_art_cache.entries[entry_idx_to_remove]
        if cache_entry == nil do continue

        album := &s.albums[cache_entry.album_idx]
        if album == nil do continue

        remove_album_art_entry_from_cache(&s.album_art_cache, entry_idx_to_remove)
        album.cover_art_cache_entry_idx = -1
    }
}

@(private = "file")
remove_album_art_entry_from_cache :: proc(cache: ^Album_Art_Cache, entry_idx: i32) {
    entry := cache.entries[entry_idx]
    if entry == nil do return

    og.destroy_texture(&entry.texture)
    free(entry)
    cache.entries[entry_idx] = nil
    cache.count -= 1

    assert(cache.count >= 0)
}

// Clears Album cover cache entirely
@(private = "file")
clear_album_art_cache :: proc(cache: ^Album_Art_Cache) {
    for &e in cache.entries {
        if e == nil do continue

        og.destroy_texture(&e.texture)
        e = nil
        free(e)
    }
    cache.count = 0
}

get_album_cover_texture :: proc(album_idx: Album_Idx) -> (txr: og.Texture, found: bool)  {
    album := s.albums[album_idx]
    if album.cover_art_cache_entry_idx >= 0 {
        cache_entry := s.album_art_cache.entries[album.cover_art_cache_entry_idx]
        cache_entry.frame = s.current_frame_rendered
        return cache_entry.texture, true
    } else {
        if len(album.cover_art_path) > 0 {
            request_cover_load(&s.album_art_load_queue, album_idx)
            return {}, false
        } else {
            return {}, false
        }
    }
    return {}, false
}

// TODO: use ini file
write_library_cache :: proc() {
}

play_selected_track :: proc(selected_track: ^Track) -> bool {
    if s.ma_sound != nil {
        ma.sound_uninit(s.ma_sound)
        s.ma_sound = nil
    }

    s.ma_sound = new(ma.sound)

    res := init_sound(&s.ma_engine, s.ma_sound, selected_track.file_path)
    if res != .SUCCESS {
        reset_playback()
        /*log.errorf(
            "ma.sound_init_from_file failed: %v. FilePath: %s", 
            res, selected_track.file_path
        )*/
        return false
    }

    sound_start_result := ma.sound_start(s.ma_sound)
    if sound_start_result == .SUCCESS {
        s.audio_state = .Playing
        s.currently_playing_track = selected_track
        ma.sound_get_length_in_seconds(s.ma_sound, &s.ma_sound_length_in_seconds)

        //app_state.trigger_notification = true
        return true
    } else {
        /*log.errorf(
            "ma.sound_start failed: %v. FilePath: %s", 
            sound_start_result, selected_track.file_path
        )*/
        reset_playback()
        return false
    }
    return false
}

reset_playback :: proc() {
    if s.ma_sound != nil {
        ma.sound_uninit(s.ma_sound)
    }

    s.ma_sound = nil
    s.audio_state = .Stopped
    s.currently_playing_track = nil
    s.ma_sound_length_in_seconds = 0
    s.current_position_in_track_queue = nil
}

init_sound :: proc(ma_engine: ^ma.engine, ma_sound: ^ma.sound, file_path: string) -> ma.result {
    // @note: windows can't handle special chars in file name
    when ODIN_OS == .Windows {
        wide := make([]u16, len(file_path) + 1)
        defer delete(wide)

        written := utf16.encode_string(wide, file_path)
        wide[written] = 0
        path_u16: [^]u16 = &wide[0]

        res := ma.sound_init_from_file_w(ma_engine, path_u16, {.STREAM}, nil, nil, ma_sound)
        return res
    } else {
        cfile_path := fmt.caprintf("%s", file_path)
        defer delete(cfile_path)

        res := ma.sound_init_from_file(ma_engine, cfile_path, {.STREAM}, nil, nil, ma_sound)
        return res
    }
}

