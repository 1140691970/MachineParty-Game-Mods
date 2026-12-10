#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod commands;
mod game;
mod pck_loader;
mod suite;

fn main() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![
            commands::get_catalog,
            commands::detect_games,
            commands::pick_game_folder,
            commands::inspect_game,
            commands::install_game_suite,
            commands::restore_game_vanilla,
            commands::set_room_capacity,
            commands::toggle_mod_enabled,
            commands::pick_mod_zip,
            commands::import_external_mod,
            commands::remove_external_mod,
            commands::launch_game,
            commands::close_game,
            commands::repair_game_via_steam,
            commands::open_author_url,
            commands::open_external_url,
        ])
        .run(tauri::generate_context!())
        .expect("error while running MachineParty Game Mods");
}
