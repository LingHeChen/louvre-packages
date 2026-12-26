use super::*;

fn run(session: &mut Session, cmd: Value) -> Result<Value> {
    session.run(serde_json::from_value(cmd)?, &Job::default())
}
fn sample() -> Session {
    let mut s = Session::default();
    assert_eq!(run(&mut s, json!({"op":"create"})).unwrap()["id"], 1);
    run(&mut s,json!({"op":"write","id":1,"options":{"values":[
        ["id","area","amount"],["001","West | Z",10],["001","West | S",50],["=1+1","East | Z",60]
    ]}})).unwrap();
    s
}
#[test]
fn page_filter_sort_export_and_reopen() -> Result<()> {
    let mut s = sample();
    let opts =
        json!({"filter":{"column":2,"value":"West"},"sort":3,"descending":true,"totalColumn":3});
    let page = run(&mut s, json!({"op":"page","id":1,"options":opts}))?;
    assert_eq!(page["total"], 2);
    assert_eq!(page["summary"], 60.0);
    assert_eq!(page["rows"][0]["cells"][0], "001");
    assert_eq!(page["rows"][0]["key"], "r3");
    let tmp = tempfile::tempdir()?;
    let path = tmp.path().join("out.xlsx");
    run(
        &mut s,
        json!({"op":"export","id":1,"path":path,"options":opts}),
    )?;
    assert!(run(&mut s, json!({"op":"save","id":1,"path":path})).is_err());
    let book = run(&mut s, json!({"op":"open","path":path}))?;
    let copy = run(
        &mut s,
        json!({"op":"page","id":book["id"],"options":{"totalColumn":3}}),
    )?;
    assert_eq!(copy["total"], 2);
    assert_eq!(copy["summary"], 60.0);
    assert_eq!(copy["rows"][0]["cells"][0], "001");
    Ok(())
}
#[test]
fn staged_changes_expire_and_invalid_writes_do_not_mutate() -> Result<()> {
    let mut s = sample();
    let preview = run(
        &mut s,
        json!({"op":"preview","id":1,"options":{"operation":"deduplicate","keys":[1]}}),
    )?;
    assert_eq!(preview["affected"], 1);
    assert!(
        run(
            &mut s,
            json!({"op":"write","id":1,"options":{"values":[["changed"],[true]]}})
        )
        .is_err()
    );
    assert!(run(&mut s, json!({"op":"page","id":1,"options":{"sheet":0}})).is_err());
    assert_eq!(
        run(&mut s, json!({"op":"page","id":1}))?["headers"][0],
        "id"
    );
    run(
        &mut s,
        json!({"op":"write","id":1,"options":{"row":3,"column":3,"values":[[22]]}}),
    )?;
    assert!(
        run(
            &mut s,
            json!({"op":"apply","id":1,"token":preview["token"]})
        )
        .is_err()
    );
    let p = run(
        &mut s,
        json!({"op":"preview","id":1,"options":{"operation":"deduplicate","keys":[1]}}),
    )?;
    run(&mut s, json!({"op":"apply","id":1,"token":p["token"]}))?;
    let page = run(
        &mut s,
        json!({"op":"page","id":1,"options":{"totalColumn":3}}),
    )?;
    assert_eq!(page["total"], 2);
    assert_eq!(page["summary"], 70.0);
    assert_eq!(page["rows"][1]["cells"][0], "=1+1");
    assert!(!s.book(1)?.book.sheets[0].is_formula((2, 0)));
    Ok(())
}
#[test]
fn split_confirm_highlight_and_cancel() -> Result<()> {
    let mut s = sample();
    let preview = run(
        &mut s,
        json!({"op":"preview","id":1,"options":{
        "operation":"split","firstColumn":2,"delimiter":"|","append":false}}),
    )?;
    assert_eq!(preview["needsConfirmation"], true);
    assert!(
        run(
            &mut s,
            json!({"op":"apply","id":1,"token":preview["token"]})
        )
        .is_err()
    );
    run(
        &mut s,
        json!({"op":"discard","id":1,"token":preview["token"]}),
    )?;
    let split = run(
        &mut s,
        json!({"op":"preview","id":1,"options":{
        "operation":"split","firstColumn":2,"delimiter":"|"}}),
    )?;
    run(&mut s, json!({"op":"apply","id":1,"token":split["token"]}))?;
    let result = run(&mut s, json!({"op":"page","id":1}))?;
    assert_eq!(result["rows"][0]["cells"][4], "Z");
    let p = run(
        &mut s,
        json!({"op":"preview","id":1,"options":{"operation":"highlight","keys":[1]}}),
    )?;
    assert_eq!(p["affected"], 2);
    run(&mut s, json!({"op":"apply","id":1,"token":p["token"]}))?;
    let book = &s.book(1)?.book;
    assert_eq!(book.sheets[0].style((1, 0)).fill, Some(0xffe19a));
    assert_ne!(book.sheets[0].style((3, 0)).fill, Some(0xffe19a));
    let job = Job::default();
    job.stop.store(true, std::sync::atomic::Ordering::Relaxed);
    assert!(s.run(Command::Close { id: 1 }, &job).is_err());
    assert!(
        run(&mut s, json!({"op":"close","id":1}))?
            .as_bool()
            .unwrap()
    );
    assert!(run(&mut s, json!({"op":"page","id":1})).is_err());
    Ok(())
}

#[test]
fn csv_input_paged_and_exported_as_real_workbook() -> Result<()> {
    let tmp = tempfile::tempdir()?;
    let path = tmp.path().join("华东.csv");
    let dest = tmp.path().join("copy.xlsx");
    std::fs::write(
        &path,
        "编号,区域,品名,金额\r\n001,华东,\"钢笔,蓝\",12\r\n002,华南,=1+1,13\r\n",
    )?;
    let mut s = Session::default();
    run(&mut s, json!({"op":"open","path":path}))?;
    let page = run(
        &mut s,
        json!({"op":"page","id":1,"options":{"limit":1,"totalColumn":4}}),
    )?;
    assert_eq!(page["total"], 2);
    assert_eq!(page["summary"], 25.0);
    assert_eq!(page["rows"][0]["cells"][2], "钢笔,蓝");
    assert!(
        run(
            &mut s,
            json!({"op":"preview","id":1,"options":{"operation":"highlight"}})
        )
        .is_err()
    );
    run(&mut s, json!({"op":"export","id":1,"path":dest}))?;
    let new_id = run(&mut s, json!({"op":"open","path":dest}))?["id"]
        .as_u64()
        .unwrap();
    let sheet = &s.book(new_id)?.book.sheets[0];
    assert!(!sheet.is_formula((2, 2)));
    let page = run(&mut s, json!({"op":"page","id":new_id}))?;
    assert_eq!(page["rows"][0]["cells"][0], "001");
    assert_eq!(page["rows"][1]["cells"][2], "=1+1");
    Ok(())
}

#[test]
fn restoring_version_expires_preview_and_preserves_redo() -> Result<()> {
    let mut s = sample();
    let v1 = run(&mut s, json!({"op":"snapshot","id":1}))?;
    run(
        &mut s,
        json!({"op":"write","id":1,"options":{"row":2,"column":3,"values":[[40]]}}),
    )?;
    let v2 = run(&mut s, json!({"op":"snapshot","id":1}))?;
    let p = run(
        &mut s,
        json!({"op":"preview","id":1,"options":{"operation":"deduplicate"}}),
    )?;
    for (version, amount) in [(&v1, 120.), (&v2, 150.)] {
        run(&mut s, json!({"op":"restore","id":1,"version":version}))?;
        assert_eq!(
            run(
                &mut s,
                json!({"op":"page","id":1,"options":{"totalColumn":3}})
            )?["summary"],
            amount
        );
    }
    assert!(run(&mut s, json!({"op":"apply","id":1,"token":p["token"]})).is_err());
    run(&mut s, json!({"op":"forget","id":1,"version":v1}))?;
    assert!(run(&mut s, json!({"op":"restore","id":1,"version":v1})).is_err());
    Ok(())
}
