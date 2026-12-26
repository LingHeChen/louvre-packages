--!strict
-- Only the measurement driver supplies this temporary directory.
local ui = require("ui")
local env = require("env")
local app = require("app")
local docx = require("docx")
local pptx = require("pptx")
local xlsx = require("xlsx")
local archive = require("archive")
local filekit = require("filekit")

local function verify()
    local root = assert(env.get("SAMPLES"), "missing fixture directory")
    local doc = root .. "/财务说明.docx"
    local deck = root .. "/演讲稿.pptx"
    local data = root .. "/年末订单.xlsx"
    local folder = await(filekit.scan(root))
    local listing = await(folder:children(folder.root.key, { limit = 10 }))
    await(folder:close())
    assert(folder.files == 3 and listing.total == 3, "file count")

    local text = await(docx.read(doc))
    assert(text.total == 4 and text.tables == 1, "paragraphs")
    assert(text.paragraphs[3].inTable and text.paragraphs[3].text == "去年预算", "table")
    local deckInfo = await(pptx.read(deck))
    local first = deckInfo.slides[1]
    assert(deckInfo.total == 2 and first.hidden and first.title == "项目 2", "slide order")
    assert(first.notes[1] == "关于去年预算", "speaker notes")

    local book = await(xlsx.open(data))
    local page = await(book:page({ limit = 10, filter = { column = 2, value = "华东" }, totalColumn = 4 }))
    await(book:close())
    assert(page.total == 12500 and #page.rows == 10 and page.summary == 3437775000, "regional orders")

    -- The driver verifies the ZIP and every extracted byte even on GUI
    -- platforms which do not attach a console to a packaged application.
    local output = root .. "/资料.zip"
    local created = await(archive.create(output, { { path = doc }, { path = deck }, { path = data } }))
    local contents = await(archive.list(output, { limit = 10 }))
    assert(created.count == 3 and #contents.entries == 3, "ZIP entries")
    await(archive.extract(output, root .. "/恢复"))
    print("VERIFIED", listing.total, contents.total, text.total, deckInfo.total, page.total)
end

return ui.app {
    title = "五个原生扩展",
    root = ui.component {
        key = "probe",
        onMount = function()
            if env.isPreview then return end
            async(function()
                local ok, err = pcall(verify)
                if not ok then print("PROBE ERROR", tostring(err)) end
                app.quit()
            end)
        end,
        render = function()
            return ui.Text { id = "probe", text = "正在验证五个原生扩展" }
        end,
    },
}
