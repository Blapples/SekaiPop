// Execute the QML navigation functions with mock openers. This tests
// handle lifetime and release order, not Qt bindings or D-Bus rendering.
function run(source) {
    const check = (ok, message) => { if (!ok) throw new Error(message) }
    const functions = ["openSubmenu", "backSubmenu", "clearSubmenus", "finishCloseMenu", "openMenu"]
    const code = functions.map(name => {
        const match = source.match(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{[\\s\\S]*?^    \\}", "m"))
        check(match, "Missing navigation function: " + name)
        return match[0]
    }).join("\n")
    const active = source.match(/readonly property var activeMenuOpener:\s*([^?\n]+)\s*\?\s*([^\n]+?)\s*:\s*([^\n]+)/)
    check(active, "Missing active opener binding")
    const build = new Function("submenuComponent", "opener", "root", "menuCard", "startPop",
        "let menuStack = [], menuItem = null, menuLeaving = true, menuReady = true, menuPinned, menuOnly, open = true;\n" +
        code + "\nreturn {openSubmenu, backSubmenu, clearSubmenus, finishCloseMenu, openMenu," +
        " get active() { return " + active[1] + " ? " + active[2] + " : " + active[3] + " }," +
        " get depth() { return menuStack.length }, get item() { return menuItem }}")
    const events = []
    let fail = false
    const opener = { name: "root", children: ["root entry"], live: true }
    const root = { source: null }
    const component = { createObject(parent, props) {
        check(parent === root, "Opener must belong to the tray")
        if (fail) return null
        const entry = props.menu
        check(entry.parent.live, "Parent released before child opens")
        events.push("open:" + entry.name)
        let handle = entry
        return {
            live: true,
            children: entry.children,
            get menu() { return handle },
            set menu(value) {
                check(value === null && this.live, "Unexpected handle release")
                check(entry.parent.live, "Parent released before child")
                this.live = false
                handle = value
                events.push("release:" + entry.name)
            },
            destroy() {
                check(!this.live, "Handle not released before deferred destruction")
                events.push("destroy:" + entry.name)
            }
        }
    }}
    const nav = build(component, opener, root, { hold() {} }, () => {})
    const entry = (name, parent) => ({ name, parent, hasChildren: true, children: [name + " entry"] })
    const expect = (expected, label) => {
        check(JSON.stringify(events) === JSON.stringify(expected), label + ": " + events.join(", "))
        events.length = 0
    }
    check(nav.active === opener && nav.depth === 0, "Initial root")
    nav.backSubmenu()
    nav.openSubmenu(null)
    nav.openSubmenu({hasChildren: false})
    fail = true
    nav.openSubmenu(entry("failed", opener))
    fail = false
    check(nav.active === opener && nav.depth === 0, "Invalid entries or failed creation changed the stack")
    expect([], "No-op navigation")

    nav.openSubmenu(entry("child", opener))
    const child = nav.active
    nav.openSubmenu(entry("grandchild", child))
    const grandchild = nav.active
    nav.openSubmenu(entry("great-grandchild", grandchild))
    check(nav.depth === 3 && nav.active.children[0] === "great-grandchild entry", "Deepest model selected")
    check(child.live && grandchild.live && opener.live, "Ancestors must remain alive")
    nav.backSubmenu()
    check(nav.active === grandchild && grandchild.live, "Back selects live parent")
    nav.backSubmenu()
    check(nav.active === child && child.live, "Second back")
    nav.backSubmenu()
    check(nav.active === opener && nav.depth === 0, "Back to root")
    expect(["open:child", "open:grandchild", "open:great-grandchild",
        "release:great-grandchild", "destroy:great-grandchild", "release:grandchild", "destroy:grandchild",
        "release:child", "destroy:child"], "Deep navigation")

    const app = { hasMenu: true }
    nav.openMenu(app, null, true)
    nav.openSubmenu(entry("a", opener))
    nav.openSubmenu(entry("b", nav.active))
    nav.finishCloseMenu()
    check(nav.depth === 0 && nav.item === null && nav.active === opener, "Close resets stack and item")
    expect(["open:a", "open:b", "release:b", "destroy:b", "release:a", "destroy:a"], "Close deepest first")

    nav.openMenu(app, null, true)
    nav.openSubmenu(entry("old", opener))
    nav.openSubmenu(entry("nested", nav.active))
    const nextApp = { hasMenu: true }
    nav.openMenu(nextApp, null, true)
    check(nav.depth === 0 && nav.item === nextApp && nav.active === opener, "Switch app resets stack")
    expect(["open:old", "open:nested", "release:nested", "destroy:nested", "release:old", "destroy:old"], "Switch deepest first")
    nav.clearSubmenus()
    expect([], "Repeated cleanup")

    check(/id:\s*opener\s+menu:\s*root\.menuItem\s*\?\s*root\.menuItem\.menu\s*:\s*null/.test(source), "Root must stay bound to app")
    check(/entries:\s*root\.activeMenuOpener\.children/.test(source), "View uses selected opener")
    check(/onBackRequested:\s*root\.backSubmenu\(\)/.test(source), "Back wired")
    check(/onSubmenuRequested:\s*entry\s*=>\s*root\.openSubmenu\(entry\)/.test(source), "Submenu wired")
}

run(require("fs").readFileSync(require("path").join(__dirname, "../../modules/sekai/bar/TrayPopups.qml"), "utf8"))
console.log("tray_submenu_test: all checks passed")
