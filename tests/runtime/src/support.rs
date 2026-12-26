use louvre_ui::{Bundle, Host, Imports, Result, Runtime};
use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
    time::{Duration, Instant},
};

pub fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

pub fn bundle(code: &str, names: &[&str]) -> Result<Bundle> {
    let mut files = BTreeMap::from([("src/main.luau".into(), code.to_owned())]);
    let mut imports = Imports::new();
    let mut direct = BTreeMap::new();
    for &name in names {
        let dir = root().join(format!("packages/{name}/src"));
        for file in fs::read_dir(dir).unwrap() {
            let path = file.unwrap().path();
            if path.extension().and_then(|s| s.to_str()) == Some("luau") {
                let leaf = path.file_name().unwrap().to_str().unwrap();
                let key = format!("packages/{name}/src/{leaf}");
                files.insert(key, fs::read_to_string(path).unwrap());
            }
        }
        direct.insert(name.into(), format!("packages/{name}/src/index.luau"));
        imports.insert(name.into(), BTreeMap::new());
    }
    imports.insert("".into(), direct);
    Bundle::new("src/main.luau", files)?.with_imports(imports)
}

pub fn run_with(host: Host, code: &str, names: &[&str]) -> Result<Runtime> {
    host.load_bundle(bundle(code, names)?)
}

pub fn run(code: &str, names: &[&str]) -> Result<Runtime> {
    run_with(Host::new(), code, names)
}

pub fn drain(rt: &mut Runtime) -> Result<()> {
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        rt.poll()?;
        if rt.pending_tasks() == 0 && rt.resources().timers == 0 {
            return Ok(());
        }
        assert!(Instant::now() < deadline, "pending {:?}", rt.resources());
        std::thread::sleep(Duration::from_millis(1));
    }
}
