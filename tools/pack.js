// Makes data/words.pack and data/sounds from a checkout of Qwerty Learner: node tools/pack.js <checkout>
// Every distinct entry is stored once, sorted, in blocks that are deflated on their own. A dictionary is a list of entry numbers.
const fs = require('fs'), path = require('path'), zlib = require('zlib')
const { execFileSync } = require('child_process')
const web = path.resolve(process.argv[2]), out = path.join(__dirname, '..', 'data')
const req = (m) => require(require.resolve(m, { paths: [web] }))
const tmp = path.join(require('os').tmpdir(), 'shelves.cjs')
async function main() {
await req('esbuild').build({
  stdin: { contents: `export {arrangedTabs} from '@/pages/Gallery-N/shelves'; export {supersededDictionaries} from '@/resources/dictionaryShelves'; export {idDictionaryMap} from '@/resources/dictionary'; export {libraryArticles} from '@/resources/articles'`, resolveDir: web, loader: 'ts' },
  bundle: true, platform: 'node', format: 'cjs', outfile: tmp, logLevel: 'error',
  plugins: [{ name: 'a', setup(b) {
    b.onResolve({ filter: /^@\/i18n/ }, () => ({ path: 'i18n', namespace: 'stub' }))
    b.onLoad({ filter: /.*/, namespace: 'stub' }, () => ({ contents: 'export const getShelfText=(s)=>s; export const getDictionaryName=(d)=>d.name; export default {t:(k)=>k}' }))
    b.onResolve({ filter: /^@\/utils$/ }, () => ({ path: 'utils', namespace: 'u' }))
    b.onLoad({ filter: /.*/, namespace: 'u' }, () => {
      const s = fs.readFileSync(path.join(web, 'src/utils/index.ts'), 'utf8')
      const cut = (n) => { const i = s.indexOf(`export function ${n}`); return s.slice(i, s.indexOf('\n}\n', i) + 3) }
      return { loader: 'ts', resolveDir: path.join(web, 'src'), contents: `import {CHAPTER_LENGTH} from '@/constants'; import range from '@/utils/range'\n` + cut('calcChapterCount') + cut('splitChapters') }
    })
    b.onResolve({ filter: /^@\// }, (a) => { const p = path.join(web, 'src', a.path.slice(2)); for (const e of ['.ts', '.tsx', '/index.ts']) if (fs.existsSync(p + e)) return { path: p + e } })
  } }],
})
const { arrangedTabs, supersededDictionaries, idDictionaryMap, libraryArticles } = require(tmp)
const json = (f) => JSON.parse(fs.readFileSync(path.join(web, f), 'utf8').replace(/^\uFEFF/, ''))

const library = json('examples/en.json'), other = json('examples/other-meanings.json')
const meaningKey = (t) => { const s = [].concat(t || []).join('；'); return s.replace(/[^\u4e00-\u9fff]/g, '') || s.trim() }
function example(name, trans) {
  const key = meaningKey(trans)
  const o = Object.hasOwn(other, name) && other[name].find((m) => m.for.some((t) => meaningKey(t) === key))
  if (o) return o.en ? o : undefined
  return Object.hasOwn(library, name) ? library[name] : undefined
}
const clean = (s) => String(s ?? '').replace(/[\t\r\n\x1c-\x1f]+/g, ' ').trim()
const tidy = (s) => clean(s).replace(/\s*([，；。、：？！])\s*/g, '$1')
const typed = (s) => clean(s).replace(/…/g, '..').replace(/[\u2018\u2019\u201a\u201b]/g, "'").replace(/[\u201c-\u201f]/g, '"').replace(/\u00a0/g, ' ')

const entries = new Map(), dicts = []
function add(fields) { const line = fields.join('\t'); if (!entries.has(line)) entries.set(line, 0); return line }
function readDict(d) {
  return json('public' + d.url).map((w) => {
    const trans = [].concat(w.trans ?? []).filter((t) => typeof t !== 'object').map(tidy).filter(Boolean)
    const e = d.language === 'en' ? example(w.name, w.trans) : undefined
    return add([typed(w.name), trans.join('\x1f'), clean(w.usphone), clean(w.ukphone), clean(w.notation), ...(e ? [clean(e.en), clean(e.zh), clean(e.form), e.tatoeba ? `${e.tatoeba.id} ${clean(e.tatoeba.author)}` : ''] : [])])
  })
}
const catalog = []
function put(d, label = '') {
  const lines = readDict(d).filter((l) => l.split('\t')[0])
  if (lines.length === 0) throw new Error('empty ' + d.id)
  if (d.sections && d.sections.at(-1).end !== lines.length) console.warn('sections do not fit', d.id, d.sections.at(-1).end, lines.length)
  const sections = (d.sections ?? []).map((s) => [clean(s.name), s.start, s.end].join('\x1f')).join('\x1e')
  catalog.push(['D', dicts.length, d.id, clean(d.name), clean(d.description), lines.length, d.language, 'word', label, sections].join('\t'))
  dicts.push(lines)
}
for (const tab of arrangedTabs) {
  catalog.push('T\t' + tab.name)
  for (const s of tab.shelves) {
    catalog.push(['S', s.name, s.hint ?? ''].join('\t'))
    for (const b of s.blocks) {
      if (b.set) { catalog.push(['G', b.set.name, b.set.note ?? ''].join('\t')); b.set.volumes.forEach(([id, n]) => put(idDictionaryMap[id], n)); catalog.push('E') }
      else b.dictionaries.filter((d) => !(d.id in supersededDictionaries)).forEach((d) => put(d))
    }
  }
}
// Words of plant pathology and microbiology from MycoTrans, picked by how many papers use them, the most used first.
const mycology = {
  病害与防治: ['植物病害与防治', '病害、症状、农药和害虫'], 致病与免疫: ['致病与植物免疫', '侵染过程、致病机理和抗病性'], 真菌学: ['真菌学', '真菌的结构、形态描述和分类用词'],
  微生物学: ['微生物学与生态', '细菌、群落、发酵和根际微生物'], 拉丁学名: ['常见拉丁学名', '病原菌、食用菌、寄主和害虫的学名'], 实验与分子: ['实验与分子生物学', '实验方法、分子生物学和论文常见缩写'], 作物与土壤: ['作物与土壤', '栽培、生育期、土壤和肥料'],
}
const special = fs.readFileSync(path.join(__dirname, 'junyi.tsv'), 'utf8').trim().split('\n').map((l) => l.split('\t'))
catalog.push('T\t专业', ['S', '菌译 · 植物病理与微生物', '论文里常见的词，越常见越靠前'].join('\t'))
Object.entries(mycology).forEach(([kind, [name, about]], i) => {
  const lines = special.filter((w) => w[0] === kind).map(([, n, zh, us = '', uk = '', hasExample]) => {
    const e = hasExample ? library[n] : undefined
    return add([typed(n), tidy(zh), us, uk, '', ...(e ? [clean(e.en), clean(e.zh), clean(e.form), e.tatoeba ? `${e.tatoeba.id} ${clean(e.tatoeba.author)}` : ''] : [])])
  })
  catalog.push(['D', dicts.length, `junyi-${i + 1}`, name, about, lines.length, 'en', 'word', '', ''].join('\t'))
  dicts.push(lines)
})
catalog.push('T\t文章')
const kinds = { fable: '寓言', story: '故事', poem: '诗', classic: '名著选段', speech: '演讲', life: '健康与生活', nonfiction: '纪实', tech: '技术' }
const credits = []
for (const [kind, name] of Object.entries(kinds)) {
  catalog.push(['S', name, ''].join('\t'))
  for (const a of libraryArticles.filter((x) => x.kind === kind)) {
    const lines = json(`public/article-texts/${a.id}.json`).flat(9).map((l) => add([typed(l.en), clean(l.zh), '', '', '']))
    catalog.push(['D', dicts.length, 'article:' + a.id, a.titleZh, `${a.title} · ${a.about}`, lines.length, 'en', 'article', '', ''].join('\t'))
    credits.push(`${a.title} | ${a.author}${a.year ? ', ' + a.year : ''} | ${a.license ?? 'public domain'} | ${a.original ?? a.source}${a.licenseUrl ? ' | ' + a.licenseUrl : ''}${a.changes ? ' | changed: ' + a.changes.join(', ') : ''}`)
    dicts.push(lines)
  }
}
const all = [...entries.keys()].sort(); all.forEach((l, i) => entries.set(l, i))
const PER = 2048, blocks = [], deflate = (b) => ({ raw: b.length, data: zlib.deflateRawSync(b, { level: 9, memLevel: 9 }) })
for (let i = 0; i < all.length; i += PER) blocks.push(deflate(Buffer.from(all.slice(i, i + PER).join('\n'))))
const lists = dicts.map((lines) => {
  const bytes = []; let last = 0
  for (const l of lines) { const n = entries.get(l); let z = n >= last ? (n - last) * 2 : (last - n) * 2 - 1; last = n; while (z > 127) { bytes.push((z & 127) | 128); z = Math.floor(z / 128) } bytes.push(z) }
  return deflate(Buffer.from(bytes))
})
const parts = [...blocks, ...lists, deflate(Buffer.from(catalog.join('\n')))]
const head = Buffer.alloc(16 + parts.length * 12); head.write('QP01', 0, 'latin1')
;[blocks.length, PER, lists.length].forEach((v, i) => head.writeUInt32LE(v, 4 + i * 4))
let off = head.length
parts.forEach((p, i) => { head.writeUInt32LE(off, 16 + i * 12); head.writeUInt32LE(p.data.length, 20 + i * 12); head.writeUInt32LE(p.raw, 24 + i * 12); off += p.data.length })
fs.mkdirSync(path.join(out, 'sounds'), { recursive: true })
fs.writeFileSync(path.join(out, 'words.pack'), Buffer.concat([head, ...parts.map((p) => p.data)]))
fs.writeFileSync(path.join(out, 'article-credits.txt'), credits.join('\n') + '\n')
// Mono, 16 bit, 44.1 kHz, without the silence before the click: a sound that starts late feels wrong under the fingers.
const snd = path.join(web, 'public/sounds')
for (const f of [...fs.readdirSync(path.join(snd, 'key-sound')).map((f) => 'key-sound/' + f), 'beep.wav', 'correct.wav'])
  execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', path.join(snd, f), '-af', 'silenceremove=start_periods=1:start_threshold=-50dB', '-ac', '1', '-ar', '44100', '-c:a', 'pcm_s16le', '-map_metadata', '-1', '-fflags', '+bitexact', path.join(out, 'sounds', path.basename(f).replace(/\.\w+$/, '.wav').replace(/^beep/, '_wrong').replace(/^correct/, '_right'))])
console.log({ entries: all.length, dicts: dicts.length, bytes: off, blocks: blocks.length })
}
main().catch((e) => { console.error(e); process.exit(1) })
