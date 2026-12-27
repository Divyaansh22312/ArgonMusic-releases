#[flutter_rust_bridge::frb(sync)]
pub fn greet(name: String) -> String {
    crate::crash_handler::catch_ffi_val("greet", String::new(), || {
        format!("Hello, {name}!")
    })
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    crate::crash_handler::init_crash_handler();
    flutter_rust_bridge::setup_default_user_utils();
}

#[flutter_rust_bridge::frb(sync)]
pub fn discord_rpc_connect(client_id: Option<String>) -> bool {
    crate::crash_handler::catch_ffi_val("discord_rpc_connect", false, || {
        crate::discord_rpc::connect(client_id)
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn discord_rpc_set_activity(activity_json: String) -> bool {
    crate::crash_handler::catch_ffi_val("discord_rpc_set_activity", false, || {
        crate::discord_rpc::set_activity(&activity_json)
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn discord_rpc_clear_activity() -> bool {
    crate::crash_handler::catch_ffi_val("discord_rpc_clear_activity", false, || {
        crate::discord_rpc::clear_activity()
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn discord_rpc_disconnect() {
    crate::crash_handler::catch_ffi_val("discord_rpc_disconnect", (), || {
        crate::discord_rpc::disconnect();
    });
}

#[flutter_rust_bridge::frb(sync)]
pub fn discord_rpc_get_status() -> String {
    crate::crash_handler::catch_ffi_val("discord_rpc_get_status", "DISCONNECTED".to_string(), || {
        crate::discord_rpc::get_status()
    })
}
