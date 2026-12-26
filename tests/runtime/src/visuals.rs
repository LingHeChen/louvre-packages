use super::support::{drain, run};
use louvre_ui::{Event, Result};

#[test]
fn chart_bounds_signed_baseline_theme_and_empty_state() -> Result<()> {
    let mut app = run(
        r##"
        local ui,charts=require("ui"),require("charts")
        assert(not pcall(charts.Bar,{label="nan",values={0/0}}))
        assert(not pcall(charts.Line,{label="infinite",values={math.huge}}))
        assert(not pcall(charts.Bar,{label="too many",values=table.create(129,2)}))
        return ui.Column{
            charts.Bar{id="bars",label="净值",values={-5,0,8}},
            charts.Line{id="flat",label="持平",values={3,3,3}},
            charts.Sparkline{id="point",label="一个值",values={1}},
            charts.Sparkline{id="empty",label="趋势",values={}},
            charts.Line{id="extreme",label="极值",values={-1e308,1e308}},
            charts.Line{id="dense",label="极限",values=table.create(256, 1)},
            ui.Button{id="dark",text="切换",onClick=function() ui.theme("dark") end},
        }
    "##,
        &["charts"],
    )?;
    let bars = app.frame().find("bars").unwrap();
    assert_eq!(bars.children.len(), 3);
    assert_eq!(app.frame().find("point").unwrap().children.len(), 1);
    assert_eq!(app.frame().find("empty").unwrap().text, "暂无数据");
    let ink = bars.children[2].paint;
    app.dispatch("dark", Event::Press)?;
    assert_ne!(app.frame().find("bars").unwrap().children[2].paint, ink);
    app.unmount()
}

#[test]
fn history_coalesces_and_rolls_back_a_failed_restore() -> Result<()> {
    let mut app = run(
        r#"
        local ui,history,task=require("ui"),require("history"),require("task")
        local result=ui.state("pending")
        local freed={}
        local fail=false
        local h=history.new(0, {limit=2,restore=function(n)
            await(task.sleep(2))
            assert(not fail,"reject this restore")
        end,release=function(v) table.insert(freed,v) end})
        async(function()
            assert(not await(h:undo()))
            h:push(1,"edit")
            h:push(2,"edit")
            assert(#freed==1 and freed[1]==1 and h.dirty:get())
            h:markSaved()
            h:push(3,"edit")
            fail=true
            local ok=pcall(function() await(h:undo()) end)
            assert(not ok and h.current:get()==3 and h.canUndo:get() and not h.busy:get())
            fail=false
            local before=h:undo()
            assert(not pcall(function() h:push(7) end))
            assert(await(before))
            assert(h.current:get()==2 and not h.dirty:get())
            assert(await(h:redo()))
            assert(await(h:undo()))
            h:push(4)
            assert(not await(h:redo()) and freed[2]==3)
            h:push(5)
            assert(freed[3]==0)
            local cancelled=h:undo()
            task.cancel(cancelled)
            assert(not h.busy:get() and h.current:get()==5)
            h:dispose()
            h:dispose()
            assert(#freed==6 and not h.canUndo:get() and h.current:get()==nil)
            result:set("ok")
        end)
        return ui.Text{id="test",text=result}
    "#,
        &["history"],
    )?;
    drain(&mut app)?;
    assert_eq!(app.frame().find("test").unwrap().text, "ok");
    app.unmount()
}
