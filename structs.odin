package main

import og "ogui"

SCROLL_INCREMENT :: 5

// Colors
DARK_GRAY :: og.Color{ 29, 29, 29, 1 }
LESS_DARK_GRAY :: og.Color{ 50, 50, 50, 1 }
BG_COLOR :: DARK_GRAY
ACCENT_COLOR :: og.Color{229,148,0, 1}
LIGHT_GRAY :: og.Color{ 100, 100, 100, 1 }
TEXT_COLOR :: og.Color{ 200, 200, 200, 1}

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

Playback_Mode :: enum {
    Normal,
    Repeat_Queue,
    Repeat_One,
}

Ui_Manager :: struct {
    mx, my: f32,              // Current mouse x and y
    press_x, press_y: f32,    // Where mouse was pressed
    lmb_pressed: bool,
    lmb_released: bool,
    lmb_held: bool,

    rmb_pressed: bool,

    scroll_up: bool,
    scroll_down: bool,
}

Artist :: struct {
    name: string,
    albums: [dynamic]^Album,
}

Artist_List_Item :: struct {
    bounds: og.Rect,
    text_pos_y: f32,

    artist: ^Artist,
    artist_name: string,
    artist_albums: [dynamic]^Album,
    album_count: i32,

    display_text: [50]u8,            // "{artist_name} ({album_count})"

    expand_btn: og.Rect,
    expanded: bool,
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
    search_icon_texture: og.Texture,
    user_icon_texture: og.Texture,
    album_icon_texture: og.Texture,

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

    rebuild_rows: bool,
    data: [dynamic]Row,

    selected_row_idx: i32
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
Button :: struct {
    bounds: og.Rect,
    text: og.Text,
    is_active: bool
}

Player_Controls_Panel :: struct {
    bounds: og.Rect,
    currently_playing_bounds: og.Rect,
    progress_bar: og.Rect,
}

Window_Header :: struct {
    bounds: og.Rect,
    library_button: Button,
    playlist_button: Button,
}

Scroll_State :: struct {
    offset_y: f32
}

Sidebar :: struct {
    bounds: og.Rect,
    dragging: bool,

    scroll: Scroll_State,
}

Context_Menu :: struct {
    bounds: og.Rect,
    is_open: bool,
    track: ^Track,
}

Command_Palette :: struct {
    bounds: og.Rect,
    is_open: bool,

    input: [dynamic]rune,
    cursor_pos_in_input: i32,

    search_results: [dynamic]Search_Result_Row
}

Command :: enum {
    Create_Playlist,
    Change_Library_Path,
    Change_Theme
}

Result_Row_Type :: enum {
    Command,
    Track,
    Album,
    Artist
}

Search_Result_Row :: struct {
    type: Result_Row_Type,
    track: ^Track,
    album: ^Album,
    artist: ^Artist,
    cmd: Command,

    selected: bool,         // Is row selected
    similarity: f32
}
