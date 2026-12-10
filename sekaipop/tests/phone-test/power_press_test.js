// The phone's Power button (PhoneBody.qml) is pushed in while it is pressed, on the 2.5D phone
// (the stack of copies moves toward the wall) and on the 2D one (the flat button slides into the
// edge). The QML can't be run here, so the wiring is read from source. Run: node power_press_test.js
const fs = require('fs'), assert = require('assert')
const P = fs.readFileSync(__dirname + '/../../modules/sekai/phone/PhoneBody.qml', 'utf8')

// one press value, animated, held at least a moment so a quick tap still shows
assert.ok(/property real powerPress: root\.powerDown \? 1 : 0/.test(P), 'powerPress follows the press')
assert.ok(/readonly property bool powerDown: root\.powerHeld \|\| powerHoldTimer\.running/.test(P), 'a tap is held for a moment')
assert.ok(/Behavior on powerPress \{[\s\S]*?NumberAnimation/.test(P), 'and it is animated')
assert.ok(/Easing\.OutBack/.test(P.split('Behavior on powerPress')[1].slice(0, 300)), 'it springs back out')
const hold = +P.match(/id: powerHoldTimer\s*\n\s*interval: (\d+)/)[1]
assert.ok(hold >= 80 && hold <= 200, 'the hold is short (' + hold + ' ms)')

// 2.5D: only the Power button's copies take the shorter depth; the broad lower button does not
const stack = P.split('// The Power button\'s own copies')
assert.strictEqual(stack.length, 2, 'the power copies are their own repeater')
assert.ok(/root\.powerStickNow \/ root\.buttonSlices/.test(stack[1]), 'their depth is the pressed depth')
assert.ok(!/powerSlice/.test(stack[0]), 'the shared stack no longer holds the power button')
// (only the lower button's own repeater, the last one before the Power button's: since c945a1d the
// click-away outline further up reads powerStickNow too, on purpose, to follow the pressed button)
const lower = stack[0].slice(stack[0].lastIndexOf('Repeater {'))
assert.ok(/root\.buttonStick \/ root\.buttonSlices/.test(lower) && !/powerStickNow/.test(lower), 'the lower button keeps its full depth')
const keep = +P.match(/powerKeep: ([\d.]+)/)[1]
assert.ok(keep > 0 && keep < 0.5, 'a little of the button stays out so its side shows')
assert.ok(/powerStickNow: root\.buttonStick \* \(1 - \(1 - root\.powerKeep\) \* root\.powerPress\)/.test(P))

// 2D: the button slides in and its underside closes up under it
const flat = P.split('Power button, phone facing straight on')[1].split('===== the front =====')[0]
assert.ok(/x: root\.faceWidth - 4 - root\.powerSlide \* root\.powerPress/.test(flat), 'it slides toward the body')
assert.ok(/y: root\.powerY \+ 5 \* \(1 - root\.powerPress\)/.test(flat), 'the underside closes up')

// both report the press, and the click area does not slide away from the pointer
assert.strictEqual((P.match(/root\.powerHeld = pressed/g) || []).length, 2, 'both areas set powerHeld')
// (the button's own block, cut out by its braces; the regex this replaces also matched the
// MouseArea as the next sibling, so it failed from the day it was written)
const tabAt = flat.indexOf('id: powerTab\n'), tabOpen = flat.lastIndexOf('{', tabAt)
let depth = 0, tabEnd = tabOpen
do { depth += flat[tabEnd] === '{' ? 1 : flat[tabEnd] === '}' ? -1 : 0; tabEnd++ } while (depth > 0)
const tab = flat.slice(tabOpen, tabEnd)
assert.ok(tabAt > 0 && /x: root\.faceWidth - 4 - root\.powerSlide/.test(tab), 'the sliding button is found')
assert.ok(/id: powerTabArea[\s\S]*?x: root\.faceWidth/.test(flat) && !/MouseArea/.test(tab), '2D: the click area is not the sliding button\'s child')
console.log('power press: ok')
