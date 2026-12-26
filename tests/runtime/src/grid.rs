use super::support::{drain, run};
use louvre_ui::{Event, Result};

#[test]
fn switching_queries_keeps_identity_and_discards_stale_pages() -> Result<()> {
    let mut app = run(
        r#"
        local grid=require("datagrid")
        local ui,task=require("ui"),require("task")
        local result=ui.state("pending")
        local rows={
            {key="id1",cells={"茶","20"}},
            {key="id2",cells={"苹果","10"}},
            {key="id3",cells={"桃","30"}},
        }
        local old
        local m=grid.new{pageSize=2,columns={{title="名称"},{title="金额"}},
          load=function(q)
            if q.filter=="old" then
                return task.fromCallback(function(_,cb) old=cb end)
            elseif q.filter=="invalid" then
                return async(function() return {total=2,rows={rows[1],rows[1]}} end)
            end
            return task.defer(function() return grid.localPage(rows,q) end)
          end}
        async(function()
            assert(await(m:refresh()))
            assert(m.view:get().pages==2)
            m:select("id2")
            assert(m.selected:get()==2)
            m:reset()
            m:reset()
            assert(await(m:refresh()))
            m:select("id2")
            assert(await(m:sort(2)))
            assert(m.selected:get()==1 and m.selection:get()=="id2")
            local bookmark=m:bookmark()
            assert(table.isfrozen(bookmark) and bookmark.sort==2 and bookmark.key=="id2")
            assert(await(m:go(2)) and m.selected:get()==0)
            local last=m:bookmark()
            assert(await(m:search("茶")))
            assert(await(m:restore(bookmark)) and m.selected:get()==1 and m.view:get().spec.filter=="")
            assert(not pcall(function() m:restore({page=0}) end))
            table.remove(rows)
            assert(await(m:restore(last)) and m.view:get().page==1 and m.selection:get()==nil)
            assert(await(m:refresh()) and m.view:get().page==1)
            local h=m:search("old")
            assert(await(m:search("苹果")))
            assert(task.status(h)=="cancelled")
            old({rows={},total=0})
            assert(m.view:get().total==1)
            assert(not await(m:search("invalid")) and m.failure:get():find("duplicate"))
            assert(m.view:get().rows[1].key=="id2")
            assert(await(m:search("")))
            rows[2].cells[1]="edited"
            assert(m.view:get().rows[1].cells[1]=="苹果")
            result:set("ok")
        end)
        return ui.Column{ui.Text{id="test",text=result},grid.View{id="grid",model=m},
            ui.Text{id="key",text=ui.binding(function() return m.selection:get() or "none" end)}}
    "#,
        &["datagrid"],
    )?;
    drain(&mut app)?;
    assert_eq!(app.frame().find("test").unwrap().text, "ok");
    if app.frame().find("grid.row.1").is_some() {
        app.dispatch("grid.row.1", Event::Press)?;
    } else {
        app.dispatch(
            "grid",
            Event::Row {
                index: 0,
                key: "id2".into(),
            },
        )?;
    }
    assert_eq!(app.frame().find("key").unwrap().text, "id2");
    app.unmount()
}
