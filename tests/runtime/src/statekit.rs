use super::support::{bundle, drain, run};
use louvre_ui::{Event, Result};

#[test]
fn definitions_are_scoped_and_snapshots_cannot_be_mutated_through_aliases() -> Result<()> {
    let app = run(
        r#"
        local kit, ui = require("statekit"), require("ui")
        local input = { rows = { { total = 3 } }, paid = false }
        local useCart = kit.define("cart", function(s)
            return {
                rows = s:state("records", input),
                count = s:state("count", 1, function(n) return n > 0 end),
            }
        end)
        local useSales = kit.define("sales", function(s) return { cart = useCart(s.scope) } end)
        local a, b = kit.scope(), kit.scope()
        local cart = useSales(a).cart
        assert(cart == useCart(a) and cart ~= useCart(b))
        assert(useCart() == useCart() and useCart() ~= cart)
        local other = kit.define("cart", function() return {} end)
        assert(not pcall(other, a))
        local cycle
        cycle = kit.define("loop", function(s) return cycle(s.scope) end)
        assert(not pcall(cycle, a))
        local fixed = kit.define("loop", function() return { working = true } end)
        assert(fixed(a).working)
        assert(not pcall(kit.define("bad", function() return { reset = true } end), a))
        assert(not pcall(kit.define("dupe", function(s)
            s:state("x",1)
            s:state("x",2)
            return {}
        end), a))

        input.rows[1].total = 9
        local first = cart:snapshot()
        assert(first.records.rows[1].total == 3 and not first.records.paid)
        assert(not pcall(function() first.count = 4 end))
        assert(not pcall(function() cart.rows:get().rows[1].total = 7 end))
        local recursive = {}
        recursive[1] = recursive
        for _, value in ipairs({ recursive, { [5] = 1 }, { a = 1, 3 }, { math.huge }, { function() end } }) do
            assert(not pcall(function() cart:patch({ count = 4, records = value }) end))
        end
        for _, change in ipairs({ { count = 0 }, { count = "3" }, { count = 3, typo = true } }) do
            assert(not pcall(function() cart:patch(change) end))
        end
        assert(cart:snapshot() == first and cart:revision() == 0)
        local update = { { total = 12 } }
        cart:patch({ records = update, count = 4 })
        update[1].total = 50
        assert(cart:revision() == 1 and cart.rows:get()[1].total == 12)
        assert(useCart(b).count:get() == 1)
        a:reset()
        assert(cart.count:get() == 1 and cart.rows:get() == first.records)
        cart:dispose()
        cart:dispose()
        assert(not cart:active() and not pcall(function() cart.count:set(2) end))
        assert(useCart(a) ~= cart)
        a:dispose()
        a:dispose()
        assert(not pcall(useCart, a) and useCart(b):active())
        return ui.Text { text = "scoped" }
    "#,
        &["statekit"],
    )?;
    app.unmount()
}

#[test]
fn a_patch_notifies_once_and_only_rebuilds_readers_of_changed_fields() -> Result<()> {
    let mut app = run(
        r#"
        local kit, ui = require("statekit"), require("ui")
        local useCart = kit.define("cart", function(s)
            local count = s:state("count", 1)
            local price = s:state("price", 5)
            local region = s:state("region", "江苏")
            return { count = count, region = region, sum = s:computed(function()
                return tostring(count:get() * price:get())
            end) }
        end)
        local cart = useCart()
        local hits = ui.state(0)
        local off = cart:subscribe(function(after,before)
            assert(before and after ~= before and after == cart:snapshot())
            hits:set(hits:get()+1)
        end)
        local sum = ui.component { key = "total", render = function()
            return ui.Text { id="sum", text=cart.sum:get() }
        end }
        local label = ui.component { key = "region", render = function()
            return ui.Text { id="name", text=cart.region:get() }
        end }
        return ui.Column {
            sum, label, ui.Input { id="input", model=cart.region },
            ui.Text { id="hits", text=ui.binding(function() return tostring(hits:get()) end) },
            ui.Button { id="patch", onClick=function()
                assert(useCart()==cart)
                cart:patch({price=10,count=4})
                assert(cart.sum:get()=="40")
            end },
            ui.Button { id="off", onClick=function() off(); off() end },
            ui.Button { id="reset", onClick=function() cart:reset() end },
            ui.Button { id="broken", onClick=function()
                cart:patch({count=100})
                cart:dispose()
                assert(useCart() ~= cart)
                error("abort")
            end },
        }
    "#,
        &["statekit"],
    )?;
    app.dispatch("patch", Event::Press)?;
    assert_eq!(app.frame().find("sum").unwrap().text, "40");
    assert_eq!(app.frame().find("hits").unwrap().text, "1");
    assert_eq!(app.frame().stats.rendered_components, 1);
    app.dispatch("patch", Event::Press)?;
    assert_eq!(app.frame().find("hits").unwrap().text, "1");
    assert_eq!(app.frame().stats.rendered_components, 0);
    assert!(app.dispatch("broken", Event::Press).is_err());
    app.dispatch("patch", Event::Press)?;
    assert_eq!(app.frame().find("sum").unwrap().text, "40");
    assert_eq!(app.frame().find("hits").unwrap().text, "1");
    app.dispatch("input", Event::Text("广东".into()))?;
    assert_eq!(app.frame().find("name").unwrap().text, "广东");
    assert_eq!(app.frame().find("hits").unwrap().text, "2");
    assert_eq!(app.frame().stats.rendered_components, 1);
    app.dispatch("off", Event::Press)?;
    app.dispatch("reset", Event::Press)?;
    assert_eq!(app.frame().find("sum").unwrap().text, "5");
    assert_eq!(app.frame().find("hits").unwrap().text, "2");
    app.unmount()
}

#[test]
fn leaving_a_page_detaches_subscribers_without_discarding_the_shared_model() -> Result<()> {
    let mut app = run(
        r#"
        local kit, ui = require("statekit"), require("ui")
        local useCart = kit.define("cart", function(s)
            return { count=s:state("count", 0) }
        end)
        local scope = kit.scope()
        local model = useCart(scope)
        local changes = ui.state(0)
        local all = ui.state(0)
        model:subscribe(function() all:set(all:get()+1) end, true)
        return ui.app { initial="list", data={scope=scope}, routes={
            ui.route { name="list", path="/", page=ui.page { setup=function(ctx)
                local cart = useCart(ctx.data.scope)
                return ui.Column {
                    ui.Button{id="add",onClick=function() cart.count:set(cart.count:get()+1) end},
                    ui.Button{id="next",onClick=function() ctx.router:go("details") end},
                    ui.Text{id="sum",text=ui.binding(function()
                        return string.format("%d/%d/%d",cart.count:get(),changes:get(),all:get())
                    end)},
                    ui.Button{id="close",onClick=function()
                        model:dispose()
                        ctx.router:go("done")
                    end},
                }
            end } },
            ui.route { name="details", path="/details", page=ui.page { setup=function(ctx)
                local cart = useCart(ctx.data.scope)
                assert(cart == model)
                return ui.component { key="detail", onMount=function()
                    cart:subscribe(function() changes:set(changes:get()+1) end)
                end, render=function() return ui.Column{
                    ui.Button{id="edit",onClick=function() cart.count:set(cart.count:get()+1) end},
                    ui.Button{id="back",onClick=function() ctx.router:back() end},
                } end }
            end } },
            ui.route { name="done", path="/done", page=ui.page { setup=function()
                return ui.Text{id="end",text=ui.binding(function() return tostring(all:get()) end)}
            end } },
        } }
    "#,
        &["statekit"],
    )?;
    for round in 1..=8 {
        for button in ["next", "edit", "back", "add"] {
            app.dispatch(button, Event::Press)?;
        }
        assert_eq!(
            app.frame().find("sum").unwrap().text,
            format!("{}/{}/{}", round * 2, round, round * 2 + 1)
        );
    }
    app.dispatch("close", Event::Press)?;
    assert_eq!(app.frame().find("end").unwrap().text, "17");
    app.unmount()
}

#[test]
fn optional_named_scope_restores_scalars_and_rejects_a_broken_reload() -> Result<()> {
    let code = r#"
        local kit, ui = require("statekit"), require("ui")
        local use = kit.define("cart", function(s)
            return { count=s:state("count", 1), rows=s:state("rows", { "new" }) }
        end)
        local root = kit.scope("workspace")
        local cart = use(root)
        return ui.Button { id="add", text=ui.binding(function()
            return string.format("%s/%d", cart.rows:get()[1], cart.count:get())
        end), onClick=function() cart:patch({ count=cart.count:get()+1, rows={"edited"} }) end }
    "#;
    let mut app = run(code, &["statekit"])?;
    app.dispatch("add", Event::Press)?;
    assert_eq!(app.frame().find("add").unwrap().text, "edited/2");
    assert!(
        app.reload_bundle(bundle("error('bad')", &["statekit"])?)
            .is_err()
    );
    app.reload_bundle(bundle(code, &["statekit"])?)?;
    assert_eq!(app.frame().find("add").unwrap().text, "new/2");
    app.unmount()
}

#[test]
fn hot_reload_checks_each_restored_field_before_the_first_frame() -> Result<()> {
    let code = r#"
        local kit, ui = require("statekit"), require("ui")
        local workspace = kit.scope("job")
        local useJob = kit.define("orders", function(s)
            return {
                count = s:state("count", 1, function(n) return n <= 100 end),
                note = s:state("note", "", function(t) return #t < 200 end),
                flag = s:state("flag", true, function(b) return true end),
            }
        end)
        local job = useJob(workspace)
        local beforeFirstFrame
        async(function() beforeFirstFrame = job.count:get() end)
        return ui.Button { id="job", text=ui.binding(function()
            local snap = job:snapshot()
            return string.format("%d/%d/%s/%s", beforeFirstFrame, snap.count, snap.note, tostring(snap.flag))
        end), onClick=function() job:patch({count=100, note="开票", flag=false}) end }
    "#;
    let mut app = run(code, &["statekit"])?;
    app.dispatch("job", Event::Press)?;
    assert_eq!(app.frame().find("job").unwrap().text, "1/100/开票/false");
    let stricter = code.replace("n <= 100", "n <= 9");
    app.reload_bundle(bundle(&stricter, &["statekit"])?)?;
    assert_eq!(app.frame().find("job").unwrap().text, "1/1/开票/false");
    assert!(app.dispatch("job", Event::Press).is_err());
    app.reload_bundle(bundle(code, &["statekit"])?)?;
    assert_eq!(app.frame().find("job").unwrap().text, "1/1/开票/false");
    app.dispatch("job", Event::Press)?;
    let throws = code.replace("return n <= 100", "assert(n <= 9); return true");
    app.reload_bundle(bundle(&throws, &["statekit"])?)?;
    assert_eq!(app.frame().find("job").unwrap().text, "1/1/开票/false");
    assert_eq!(app.pending_tasks(), 0);
    app.unmount()
}

#[test]
fn persistence_filters_fields_and_rejects_stale_reads_busy_writes_and_invalid_data() -> Result<()> {
    let mut app = run(
        r#"
        local ui, kit, task = require("ui"), require("statekit"), require("task")
        local use = kit.define("cart", function(s)
            return {
                region=s:state("region", "全部"),
                count=s:state("count", 0, function(n) return n >= 0 end),
                temporary=s:state("temporary", "a"),
            }
        end)
        local cart, status = use(), ui.state("waiting")
        local db, gate
        local storage = {
            get=function(k)
                assert(k == "profile")
                return task.fromCallback(function(_,cb) gate=cb end)
            end,
            set=function(k,v)
                return async(function()
                    await(task.sleep(2))
                    assert(k=="profile")
                    db = v
                    return true
                end)
            end,
            delete=function(k)
                return async(function() db = nil; return true end)
            end,
        }
        local config = { key="profile", fields={"region","count"},version=2 }
        local prefs = kit.persist(cart,storage,config)
        config.fields[1] = "temporary"
        for _, fields in ipairs({{}, {"fake"}, {"count","count"}, {[2]="region"}}) do
            assert(not pcall(kit.persist, cart, storage, { key="x", fields=fields }))
        end
        async(function()
            cart:patch({ count=4, region="西部" })
            local save = prefs:save()
            assert(prefs.busy:get() and not pcall(function() prefs:clear() end))
            cart:patch({ count=5, temporary="kept" })
            assert(await(save) and not prefs.busy:get())
            assert(db.version==2 and db.values.count==4 and db.values.region=="西部")
            assert(db.values.temporary==nil)
            local load = prefs:load()
            cart.count:set(6)
            gate(db)
            assert(not await(load) and cart.count:get()==6)
            local restore = prefs:load()
            db.values.temporary = "not allowed"
            gate(db)
            assert(await(restore) and cart.count:get()==4 and cart.temporary:get()=="kept")
            for _, invalid in ipairs({
                { version=3,values={count=9,region="重置"} },
                { version=2,values={count=-3,region="重置"} },
                { version=2,values={region="重置"} },
            }) do
                local bad = prefs:load()
                gate(invalid)
                assert(not pcall(function() await(bad) end) and not prefs.busy:get())
                assert(cart.count:get()==4 and cart.region:get()=="西部")
            end
            local cancelled = prefs:load()
            assert(task.cancel(cancelled) and not prefs.busy:get())
            gate(db)
            local reset = prefs:load()
            cart:reset()
            gate(db)
            assert(not await(reset) and cart.count:get()==0)
            assert(await(prefs:clear()) and db == nil)
            local missing = prefs:load()
            gate(nil)
            assert(not await(missing))
            local late = prefs:load()
            cart:dispose()
            gate({version=2,values={region="华北",count=29}})
            assert(not await(late) and not prefs.busy:get() and use().count:get()==0)
            status:set("done")
        end)
        return ui.Text { id="status",text=status }
    "#,
        &["statekit"],
    )?;
    drain(&mut app)?;
    assert_eq!(app.frame().find("status").unwrap().text, "done");
    app.unmount()
}

#[test]
fn unmounting_a_consumer_releases_a_pending_storage_task() -> Result<()> {
    let mut app = run(
        r#"
        local ui, kit, task = require("ui"), require("statekit"), require("task")
        local model = kit.define("m", function(s) return { x=s:state("x",1) } end)()
        local prefs = kit.persist(model, { get=function() return task.sleep(30000) end,
            set=function() error("not used") end, delete=function() error("not used") end }, {key="x"})
        local open = ui.state(true)
        local card = ui.component { key="prefs", onMount=function() prefs:load() end,
            render=function() return ui.Text { text="Loading" } end }
        return ui.Column {
            ui.Button {id="hide",onClick=function() open:set(false) end},
            ui.binding(function() return if open:get() then card else ui.Text{"unmounted"} end),
            ui.Text { id="busy",text=ui.binding(function() return tostring(prefs.busy:get()) end) },
        }
    "#,
        &["statekit"],
    )?;
    assert_eq!(app.frame().find("busy").unwrap().text, "true");
    assert!(app.resources().timers > 0);
    app.dispatch("hide", Event::Press)?;
    assert_eq!(app.frame().find("busy").unwrap().text, "false");
    assert_eq!(app.resources().timers, 0);
    assert_eq!(app.pending_tasks(), 0);
    app.unmount()
}
