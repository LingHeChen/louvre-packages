use super::*;

#[test]
fn selective_extraction_is_all_or_nothing() -> Result<()> {
    let temp = tempfile::tempdir()?;
    let base = temp.path();
    fs::write(base.join("原件.txt"), "带有中文的测试文稿")?;
    fs::write(base.join("second.txt"), "omitted")?;
    let zip = base.join("out.zip");
    let job = Job::default();
    let inputs = || {
        vec![
            Input {
                path: base.join("原件.txt"),
                name: Some("文件夹/原件.txt".into()),
            },
            Input {
                path: base.join("second.txt"),
                name: None,
            },
        ]
    };
    assert_eq!(create(&zip, inputs(), &job)?["count"], 2);
    assert!(create(&zip, inputs(), &job).is_err());
    let mut source = Archive::open(&zip, &job)?;
    assert_eq!(
        source.list(
            Page {
                offset: 1,
                limit: Some(1)
            },
            &job
        )?["entries"][0]["name"],
        "second.txt"
    );
    let target = base.join("extracted");
    assert!(
        source
            .extract(
                &target,
                Some(vec!["missing".into(), "second.txt".into()]),
                &job
            )
            .is_err()
    );
    assert!(!target.exists());
    source.extract(&target, Some(vec!["文件夹/原件.txt".into()]), &job)?;
    assert!(!target.join("second.txt").exists());
    assert_eq!(
        fs::read_to_string(target.join("文件夹/原件.txt"))?,
        "带有中文的测试文稿"
    );
    assert!(source.extract(&target, None, &job).is_err());
    assert!(!target.join("second.txt").exists());
    let stop = Job::default();
    stop.stop.store(true, std::sync::atomic::Ordering::Relaxed);
    assert!(
        source
            .extract(&base.join("cancelled"), None, &stop)
            .is_err()
    );
    assert!(!base.join("cancelled").exists());
    assert!(!fs::read_dir(base)?.any(|e| {
        e.unwrap()
            .file_name()
            .to_string_lossy()
            .starts_with(".louvre-")
    }));
    Ok(())
}
#[test]
fn staged_directory_never_clobbers_existing_output() -> Result<()> {
    let temp = tempfile::tempdir()?;
    let dst = temp.path().join("occupied");
    let stage = temp.path().join("new");
    fs::create_dir(&dst)?;
    fs::create_dir(&stage)?;
    fs::write(stage.join("pending"), "no")?;
    assert!(publish(&stage, &dst).is_err());
    assert!(stage.join("pending").exists() && !dst.join("pending").exists());
    Ok(())
}
#[test]
fn declared_sizes_are_enforced_when_streaming() -> Result<()> {
    for size in [2, 4] {
        assert!(copy(&mut &b"abc"[..], &mut Vec::new(), size, &Job::default()).is_err());
    }
    Ok(())
}
