use super::support::{bundle, drain, run};
use louvre_ui::{Event, Result, headless::Headless};

#[test]
fn package_edits_keep_keyboard_actions_live_and_roll_back_bad_reloads() -> Result<()> {
    let code = r#"
        local ui,kit=require("ui"),require("kit")
        local count=ui.state(0,"activations")
        return kit.Button{id="save",autofocus=true,
            text=ui.binding(function() return "保存 "..count:get() end),
            onClick=function() count:set(count:get()+1) end}
    "#;
    let original = bundle(code, &["kit"])?;
    let edit = |transform: fn(&str) -> String| {
        let mut files = original.files().clone();
        let src = files.get_mut("packages/kit/src/index.luau").unwrap();
        *src = transform(src);
        louvre_ui::Bundle::new(original.entry(), files)?.with_imports(original.imports().clone())
    };
    let mut app = louvre_ui::Host::new().load_bundle(original.clone())?;
    let mut view = Headless::default();
    app.render(&mut view);
    assert_eq!(view.focused(), Some("save"));
    assert!(view.key(&mut app, "enter")?);
    assert!(
        app.reload_bundle(edit(|_| "return { invalid = }".into())?)
            .is_err()
    );
    assert!(view.key(&mut app, "enter")?);
    assert_eq!(app.frame().find("save").unwrap().text, "保存 2");
    let old = view.bounds("save").unwrap().height;
    let next = edit(|src| src.replace("padding=9,", "padding=17,"))?;
    app.reload_bundle(next)?;
    app.render(&mut view);
    assert!(view.bounds("save").unwrap().height > old);
    assert_eq!(view.focused(), Some("save"));
    assert!(view.key(&mut app, "enter")?);
    assert_eq!(app.frame().find("save").unwrap().text, "保存 3");
    app.unmount()
}

#[test]
fn nav_focus_theme_and_nested_icon_render() -> Result<()> {
    let mut app = run(
        r#"
        local ui,kit,icons=require("ui"),require("kit"),require("icons")
        local pos=ui.state("start")
        local calls=ui.state(0)
        return ui.Row{
            kit.Sidebar{id="nav",title="工作台",selected=pos,
                items={{key="start",text="主页",icon=icons.home()},
                    {key="files",text="文件",icon=icons.folder()},
                    {key="hidden",text="隐藏",disabled=true}},
                onChange=function() calls:set(calls:get()+1) end},
            ui.Column{
                kit.Toolbar{title="工具栏",kit.Button{label="深色",icon=icons.moon(),id="dark",
                    onClick=function() ui.theme("dark") end}},
                kit.Section{id="panel",title="外观",kit.Setting{title="跟随系统",
                    control=ui.Toggle{id="toggle",model=ui.state(false)}}},
                kit.Empty{title="无文件",description="稍后再试"},
                kit.Loading{progress=20},kit.Loading{text="加载下一页"},
                kit.Notice{tone="error",id="message",text=ui.binding(function()
                    return pos:get()..calls:get()
                end)},
                icons.search{id="find",color="$accent"},
            },
        }
    "#,
        &["kit", "icons"],
    )?;
    let mut view = Headless::default();
    app.render(&mut view);
    let b = view.bounds("nav.files").unwrap();
    assert!(b.width > 50. && b.height > 12.);
    view.focus("nav.files")?;
    assert!(view.key(&mut app, "enter")?);
    assert!(app.frame().find("nav.files").unwrap().checked);
    app.dispatch("nav.files", Event::Press)?;
    assert_eq!(
        app.frame().find("message").unwrap().children[0].text,
        "files1"
    );
    assert!(app.frame().find("nav.hidden").unwrap().disabled);
    let old = app.frame().find("panel").unwrap().style.background;
    let ink = app.frame().find("find").unwrap().children[0].paint;
    app.dispatch("dark", Event::Press)?;
    assert_ne!(app.frame().find("panel").unwrap().style.background, old);
    assert_ne!(app.frame().find("find").unwrap().children[0].paint, ink);
    app.unmount()
}

#[test]
fn query_coalesces_discards_caches_and_retries() -> Result<()> {
    let mut app = run(
        r#"
        local task,ui,query=require("task"),require("ui"),require("query")
        local done=ui.state("pending")
        local calls={}
        local older
        local q=query.new(function(key,n)
            calls[key]=(calls[key] or 0)+1
            if key=="old" then
                return task.fromCallback(function(_,complete) older=complete end)
            end
            return async(function()
                await(task.sleep(2))
                if key=="bad" or (key=="retry" and n==1) then error("expected") end
                return key
            end)
        end,{retries=1,retryDelayMs=1,maxEntries=2})
        async(function()
            local first=q:fetch("old")
            assert(first==q:fetch("old") and calls.old==1)
            local newest=await(q:fetch("new"))
            assert(task.status(first)=="cancelled" and newest.data=="new")
            older("old")
            assert(q.result:get().data=="new")
            assert(await(q:fetch("new")).cached and calls.new==1)
            assert(await(q:refresh()).data=="new" and calls.new==2)
            local retry=await(q:fetch("retry"))
            assert(retry.data=="retry" and retry.attempt==2)
            assert(await(q:fetch("bad")).status=="error" and calls.bad==2)
            assert(await(q:fetch("new")).cached)
            await(q:fetch("third"))
            assert(not await(q:fetch("retry")).cached)
            q:invalidate()
            assert(not await(q:fetch("retry")).cached)
            local h=q:fetch("x")
            assert(q:cancel() and not q:cancel() and task.status(h)=="cancelled")
            q:dispose()
            assert(not pcall(function() q:fetch("again") end))
            done:set("ok")
        end)
        return ui.Text{text=done}
    "#,
        &["query"],
    )?;
    drain(&mut app)?;
    assert_eq!(app.frame().root.text, "ok");
    app.unmount()
}

#[test]
fn removing_a_query_component_cleans_its_tasks() -> Result<()> {
    let mut app = run(
        r#"
        local ui,task=require("ui"),require("task")
        local show=ui.state(true)
        local q=require("query").new(function() return task.sleep(30000) end)
        local panel=ui.component{key="panel",onMount=function()
            q:fetch("a")
            return function() q:dispose() end
        end,render=function() return ui.Text{"active"} end}
        return ui.Column{
            ui.Button{id="off",text="hide",onClick=function() show:set(false) end},
            ui.binding(function() if show:get() then return panel end
                return ui.Text{id="status",text=q.result:get().status}
            end),
        }
    "#,
        &["query"],
    )?;
    assert!(app.resources().timers > 0);
    app.dispatch("off", Event::Press)?;
    assert_eq!(app.resources().timers, 0);
    assert_eq!(app.frame().find("status").unwrap().text, "idle");
    app.unmount()
}

#[test]
fn forms_revalidate_peers_and_ack_only_the_submitted_values() -> Result<()> {
    let mut app = run(
        r#"
        local ui,forms,task=require("ui"),require("forms"),require("task")
        local f=forms.new({name="",confirm="",enabled=false},{name=forms.required("empty"),confirm=forms.matches("name","different")})
        local writes=ui.state(0)
        return ui.Column{
            ui.Input{id="name",model=f:field("name")},ui.Input{id="confirm",model=f:field("confirm")},
            ui.Toggle{id="enable",model=f:field("enabled")},
            ui.Button{id="save",onClick=function()
                f:submit(function(values)
                    await(task.sleep(15))
                    assert(values.name=="原文" and values.enabled)
                    writes:set(writes:get()+1)
                end)
            end},
            ui.Button{id="reset",onClick=function() f:reset() end},
            ui.Button{id="fail",onClick=function() f:submit(function() error("disk full",0) end) end},
            ui.Text{id="result",text=ui.binding(function()
                return f:error("name") or f:error("confirm") or f.failure:get()
                    or tostring(writes:get())..":"..tostring(f.dirty:get())
            end)},
        }
    "#,
        &["forms"],
    )?;
    let result = |rt: &louvre_ui::Runtime| rt.frame().find("result").unwrap().text.clone();
    app.dispatch("save", Event::Press)?;
    assert_eq!(result(&app), "empty");
    app.dispatch("name", Event::Text("原文".into()))?;
    assert_eq!(result(&app), "different");
    app.dispatch("confirm", Event::Text("原文".into()))?;
    app.dispatch("enable", Event::Press)?;
    app.dispatch("save", Event::Press)?;
    app.dispatch("save", Event::Press)?;
    app.dispatch("name", Event::Text("修改".into()))?;
    app.dispatch("confirm", Event::Text("修改".into()))?;
    drain(&mut app)?;
    assert_eq!(result(&app), "1:true");
    app.dispatch("reset", Event::Press)?;
    assert_eq!(app.frame().find("name").unwrap().text, "原文");
    assert_eq!(result(&app), "1:false");
    app.dispatch("fail", Event::Press)?;
    drain(&mut app)?;
    assert_eq!(result(&app), "disk full");
    app.unmount()
}
