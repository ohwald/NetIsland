# Site and copy audit

Run on 2026-11-28 against `site/`, `README.md` and `README.zh-CN.md`.

```sh
node tools/check-site.js
node tools/check-i18n.js
```

**13 passed, 5 warnings, 0 failed.** The language toggle passes 13 more assertions in `check-i18n.js`.

## Checks

| Check | Result | Note |
| --- | --- | --- |
| Every page string has an English entry | PASS | 71 keys |
| Every page string has a Chinese entry | PASS | 71 keys |
| No unused dictionary keys | PASS | |
| HTML defaults to `lang="en"` | PASS | English reads correctly with JavaScript off |
| Script starts in English | PASS | |
| Language is opt-in, never inferred from the browser | PASS | `localStorage` only |
| Toggle and script wired in | PASS | |
| No Chinese hard-coded in the default HTML | PASS | |
| `README.md` links to the Chinese README | PASS | |
| `README.md` opens in English | PASS | |
| No AI filler vocabulary | PASS | no "seamless", "unlock", "值得注意的是" |
| Responsive breakpoints exist | PASS | |
| Every image has alt text | PASS | 8 images, both languages |
| No three-part marketing triads | WARN | 2 `·` separators |
| One accent colour | WARN | 2 hex values |
| No decorative gradients | WARN | 2 declarations |
| No three-equal-column feature grid | WARN | present |
| Corner radii stay on a small scale | WARN | 16 / 18 / 20 px |

## Language

The site defaults to English. The header button switches to Chinese and back; the choice is stored in `localStorage` under `ni-lang`. No browser-language detection runs, so English stays the default on every visit. Both dictionaries live in `site/i18n.js`, while `site/index.html` keeps the English text in the markup so the page still reads correctly without JavaScript.

`README.md` is English and links to `README.zh-CN.md`; the Chinese file links back. GitHub cannot run a script inside a README, so the file pair is the switch.

## Warnings, in the order worth fixing

1. **Three equal columns.** `#features` uses `repeat(3, 1fr)` with six identical cards (heading plus one paragraph each). This is the most recognisable template pattern. Use one large anchor card plus two smaller ones, or a two-column rhythm.
2. **Decorative gradients.** Two `gradient()` declarations (the wallpaper and the blue glow). Keep one flat surface or a single radial accent.
3. **Large radii.** 16, 18 and 20 px appear on cards and frames. Pick one scale, for example 4 px for controls and 12 px for surfaces, then stay on it.
4. **Two accent hex values.** `#4b7cff` (dark) and `#2f62e6` (light) are one hue at two lightnesses. Declare one token and derive the other so the count is mechanically one.
5. **`·` triads.** Two strings use three dot-separated parts. They read as marketing bullets. Drop one part or use a plain sentence.

These are design debt, not build failures. `check-site.js` prints them but exits 0. Turn a warning into a `fail()` call when you want CI to enforce it.

## Skills installed in this checkout

Installed with `npx skills add`, recorded in `skills-lock.json`, and linked into `.agents/skills/`, `.claude/skills/` and `.codebuddy/skills/`. The skill directories are ignored by git; `skills-lock.json` is committed so `npx skills experimental_install` restores them.

| Skill | Used for |
| --- | --- |
| `humanizer` | English copy, structural AI tells |
| `humanizer-zh` | Chinese copy |
| `shuorenhua` | Chinese README and docs tone |
| `stop-slop` | English filler, passive voice, hedging |
| `anti-ui-slop` | Countable UI defaults: accent hues, radii, states |
| `design-taste-frontend` | Art direction and the ten-second template test |
| `frontend-ui-engineering` | Frontend anti-patterns: gradients, triplet cards, radius |

Already installed globally for this project: `emil-design-eng`, `apple-design`, `mac-design`, `design-kit`, `design-system`, `layout-grid`, `ux-design`.

## Re-run

```sh
node tools/check-site.js    # static checks on HTML, CSS, i18n.js and README
node tools/check-i18n.js   # DOM-mock test of the language toggle
```

Both have no dependencies. A non-zero exit code means at least one FAIL.
