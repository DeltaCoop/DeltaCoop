// Embeds the DeltaCoop icon (assets/icon.ico) as resource 1: Explorer's exe icon and GPUI's window icon.
fn main() {
    println!("cargo:rerun-if-changed=icon.rc");
    println!("cargo:rerun-if-changed=assets/icon.ico");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        embed_resource::compile("icon.rc", embed_resource::NONE).manifest_required().unwrap();
    }
}
