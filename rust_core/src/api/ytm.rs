use crate::crash_handler::{catch_ffi, catch_ffi_val};
pub use crate::innertube::{EngineHealthStatus, InnerTubeCategoryPage, InnerTubeGenreItem, InnerTubeShelf, InnerTubeTrack, StreamResolutionResult, YTM_CLIENT};

pub fn ytm_search(query: String) -> Result<Vec<InnerTubeTrack>, String> {
    catch_ffi("ytm_search", || YTM_CLIENT.search(&query))
}

pub fn ytm_resolve_stream(video_id: String, quality_tier: Option<String>) -> Result<StreamResolutionResult, String> {
    catch_ffi("ytm_resolve_stream", || YTM_CLIENT.resolve_stream(&video_id, quality_tier.as_deref()))
}

pub fn ytm_get_home() -> Result<Vec<InnerTubeShelf>, String> {
    catch_ffi("ytm_get_home", || YTM_CLIENT.get_home())
}

pub fn ytm_get_explore() -> Result<Vec<InnerTubeShelf>, String> {
    catch_ffi("ytm_get_explore", || YTM_CLIENT.get_explore())
}

pub fn ytm_get_moods_and_genres() -> Result<Vec<InnerTubeGenreItem>, String> {
    catch_ffi("ytm_get_moods_and_genres", || YTM_CLIENT.get_moods_and_genres())
}

pub fn ytm_get_genre_category_page(params: String) -> Result<InnerTubeCategoryPage, String> {
    catch_ffi("ytm_get_genre_category_page", || YTM_CLIENT.get_genre_category_page(&params))
}

pub fn ytm_get_related(video_id: String) -> Result<Vec<InnerTubeTrack>, String> {
    catch_ffi("ytm_get_related", || YTM_CLIENT.get_related(&video_id))
}

pub fn ytm_like_track(video_id: String, is_like: bool) -> Result<bool, String> {
    catch_ffi("ytm_like_track", || YTM_CLIENT.like_track(&video_id, is_like))
}

pub fn ytm_get_library() -> Result<Vec<InnerTubeTrack>, String> {
    catch_ffi("ytm_get_library", || YTM_CLIENT.get_library())
}

pub fn ytm_browse_album_or_playlist(browse_id: String) -> Result<Vec<InnerTubeTrack>, String> {
    catch_ffi("ytm_browse_album_or_playlist", || YTM_CLIENT.browse_album_or_playlist(&browse_id))
}

#[flutter_rust_bridge::frb(sync)]
pub fn ytm_get_engine_status() -> Result<EngineHealthStatus, String> {
    catch_ffi("ytm_get_engine_status", || Ok(YTM_CLIENT.get_engine_status()))
}

pub fn ytm_update_engine(remote_url: Option<String>) -> Result<String, String> {
    catch_ffi("ytm_update_engine", || YTM_CLIENT.update_music_engine(remote_url))
}

#[flutter_rust_bridge::frb(sync)]
pub fn ytm_set_auth_cookies(cookies: String) -> Result<(), String> {
    catch_ffi("ytm_set_auth_cookies", || {
        YTM_CLIENT.set_auth_cookies(&cookies);
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn ytm_clear_auth() -> Result<(), String> {
    catch_ffi("ytm_clear_auth", || {
        YTM_CLIENT.clear_auth();
        Ok(())
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn ytm_is_authenticated() -> bool {
    catch_ffi_val("ytm_is_authenticated", false, || YTM_CLIENT.is_authenticated())
}

#[flutter_rust_bridge::frb(sync)]
pub fn ytm_save_encrypted_auth(auth_json: String) -> Result<(), String> {
    catch_ffi("ytm_save_encrypted_auth", || crate::innertube::save_encrypted_auth(&auth_json))
}

#[flutter_rust_bridge::frb(sync)]
pub fn ytm_load_encrypted_auth() -> Result<Option<String>, String> {
    catch_ffi("ytm_load_encrypted_auth", || crate::innertube::load_encrypted_auth())
}

#[flutter_rust_bridge::frb(sync)]
pub fn ytm_delete_encrypted_auth() -> Result<(), String> {
    catch_ffi("ytm_delete_encrypted_auth", || crate::innertube::delete_encrypted_auth())
}
