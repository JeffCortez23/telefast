#[cfg(not(target_os = "android"))]
fn main() -> anyhow::Result<()> {
    telefast_mobile_rs::run_desktop_preview()
}

#[cfg(target_os = "android")]
fn main() {}
