use super::support::{drain, run};

#[test]
fn bounded_queue_orders_retries_cancellation_and_finalization() -> louvre_ui::Result<()> {
    let mut app = run(
        r#"
        local ui,task,jobs=require("ui"),require("task"),require("jobs")
        local result=ui.state("pending")
        local q=jobs.new({capacity=3,concurrency=1})
        local calls={}
        local gate
        local old=q:submit("first",function(report)
            report(65)
            report(15)
            return await(task.fromCallback(function(_,cb) gate=cb end))
        end)
        local skip=q:submit("skip",function() error("cannot run") end)
        local next=q:submit("retry",function(report,n)
            table.insert(calls,n)
            if n<2 then error("transient") end
            report(50)
            return 42
        end,{retries=1,delayMs=2})
        async(function()
            assert(q.active:get()==1 and q.waiting:get()==2 and old.state:get().progress==65)
            assert(not pcall(function() q:submit("overflow",function() end) end))
            assert(skip:cancel())
            assert(not skip:cancel() and await(skip:wait()).status=="cancelled")
            assert(old:cancel())
            assert((await(old:wait())).status=="cancelled")
            gate("ignored")
            local done=await(next:wait())
            assert(done.status=="success" and done.progress==100 and done.data==42 and #calls==2)
            assert(q.active:get()==0 and q.waiting:get()==0)
            local broken=q:submit("broken",function() error("x") end)
            assert(await(broken:wait()).status=="error")
            local a=q:submit("late",function() await(task.sleep(5000)) end)
            local b=q:submit("queued",function() error("should not run") end)
            q:dispose()
            assert(a.state:get().status=="cancelled" and b.state:get().status=="cancelled")
            assert(not pcall(function() q:submit("x",function() end) end))
            result:set("ok")
        end)
        return ui.Text{id="test",text=result}
    "#,
        &["jobs"],
    )?;
    drain(&mut app)?;
    assert_eq!(app.frame().find("test").unwrap().text, "ok");
    app.unmount()
}

#[test]
fn tree_coalesces_loading_ignores_old_roots_and_keeps_keys() -> louvre_ui::Result<()> {
    let mut app = run(
        r#"
        local ui,task,tree=require("ui"),require("task"),require("treeview")
        local result=ui.state("pending")
        local gate
        local calls=0
        local roots={{key="root",branch=true,label="项目"}}
        local m=tree.new{roots=roots,load=function(e)
            calls+=1
            if e.key=="folder" then
                return async(function() return {{key="root",label="invalid"}} end)
            end
            if calls<=2 then
                return task.fromCallback(function(_,cb) gate=cb end)
            end
            return async(function()
                return {{key="folder",label="资料",branch=true},{key="note",label="便签"}}
            end)
        end}
        async(function()
            local first=m:expand("root")
            assert(m:expand("root")==first and calls==1)
            m:collapse("root")
            assert(task.status(first)=="cancelled")
            gate({{key="late",label="stale"}})
            local old=m:expand("root")
            m:reset(roots)
            assert(task.status(old)=="cancelled")
            gate({{key="older",label="old"}})
            assert(#m.rows:get()==1 and await(m:expand("root")))
            assert(#m.rows:get()==3)
            assert(not await(m:expand("folder")))
            assert(m.rows:get()[2].error and #m.rows:get()==3)
            m:select("note")
            m:collapse("root")
            assert(m.selected:get()=="root")
            assert(await(m:expand("root")) and calls==4)
            assert(m.selected:get()=="note")
            assert(not pcall(function() m:reset({roots[1],roots[1]}) end))
            assert(#m.rows:get()==3)
            result:set("ok")
        end)
        return ui.Column{ui.Text{id="test",text=result},
            tree.View{id="tree",model=m,pageSize=2},
            ui.Text{id="selected",text=ui.binding(function() return m.selected:get() or "none" end)}}
    "#,
        &["treeview"],
    )?;
    drain(&mut app)?;
    assert_eq!(app.frame().find("test").unwrap().text, "ok");
    app.dispatch("tree.next", louvre_ui::Event::Press)?;
    app.dispatch("tree.row.3", louvre_ui::Event::Press)?;
    assert_eq!(app.frame().find("selected").unwrap().text, "note");
    app.unmount()
}

#[test]
fn large_tree_uses_native_rows_and_validates_keys_across_pages() -> louvre_ui::Result<()> {
    use louvre_ui::{Event, headless::Headless};
    let mut app = run(
        r#"
        local ui,tree=require("ui"),require("treeview")
        local items={}
        for i=1,2400 do table.insert(items,{key="row"..i,label="目录"..i}) end
        local m=tree.new{roots=items,load=function() error("leaf") end}
        return ui.Column{tree.View{id="files",model=m,height=136,pageSize=512},
            ui.Text{id="selected",text=ui.binding(function() return m.selected:get() or "none" end)}}
    "#,
        &["treeview"],
    )?;
    let mut view = Headless::default();
    app.render(&mut view);
    let visible = view.rows_in_view("files")?;
    assert_eq!(visible.len(), 4);
    assert_eq!(visible[0].key, "row1");
    app.dispatch("files.next", Event::Press)?;
    app.render(&mut view);
    assert_eq!(view.rows_in_view("files")?[0].key, "row513");
    assert!(
        app.dispatch(
            "files",
            Event::Row {
                index: 0,
                key: "row1".into()
            }
        )
        .is_err()
    );
    assert_eq!(app.frame().find("selected").unwrap().text, "none");
    app.dispatch(
        "files",
        Event::Row {
            index: 0,
            key: "row513".into(),
        },
    )?;
    assert_eq!(app.frame().find("selected").unwrap().text, "row513");
    app.unmount()
}
