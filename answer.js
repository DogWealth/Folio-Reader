import { marked } from 'marked'
import DOMPurify from 'dompurify'
import katex from 'katex'

// Protect TeX before Markdown can consume its line breaks, underscores and backslashes.
// Code examples and escaped delimiters stay literal. Only KaTeX creates formula nodes.
const segments = new RegExp(
  [
    /^([ \t]*)(\x60{3,}|~{3,})([^\n]*)\n([\s\S]*?)^[ \t]*\2[ \t]*$/.source,
    /(\x60+)[^\n]*?\5(?!\x60)/.source,
    /\\[\\$]/.source,
    /\$\$([\s\S]*?)\$\$/.source,
    /\\\[([\s\S]*?)\\\]/.source,
    /\\\(([\s\S]*?)\\\)/.source,
    /\$(?![\s$])((?:\\[^\n]|[^$\\\n])+?)(?<!\s)\$(?!\d)/.source,
    /(\*\*[^*\n]+)([：，。！？；:）】)])\*\*(?=\S)/.source,
  ].join('|'),
  'gmu',
)

function protect(source, formulas) {
  return source.replace(
    segments,
    (raw, indent, fence, lang, body, ticks, block, square, parens, inline, label, punctuation) => {
      if (label)
        return '）】)'.includes(punctuation) ? label + punctuation + '** ' : label + '**' + punctuation
      if (ticks || (fence && !/^(?:math|latex|tex)$/i.test(lang.trim()))) return raw
      const tex = (body ?? block ?? square ?? parens ?? inline)?.trim()
      if (!tex) return raw
      const displayMode = inline === undefined && parens === undefined
      const index = formulas.push({ tex, displayMode }) - 1
      return (indent || '') + '\uE000' + index + '\uE001'
    },
  )
}

function formula({ tex, displayMode }) {
  const node = document.createElement('span')
  node.className = displayMode ? 'math-block' : 'math-inline'
  try {
    katex.render(tex, node, {
      displayMode,
      trust: false,
      strict: 'ignore',
      throwOnError: true,
      maxExpand: 400,
      maxSize: 20,
    })
  } catch {
    node.className = 'math-fallback'
    node.textContent = tex
    node.title = '此公式无法排版，已保留原文'
  }
  return node
}

// Measure only after the panel is visible. Keep long equations scrollable at a
// readable minimum instead of clipping the left half of a centered fraction.
const widths = new ResizeObserver((entries) => {
  for (const { target, contentRect } of entries) {
    const expr = target.querySelector('.katex-display')
    if (!expr || !contentRect.width) continue
    const natural = expr.offsetWidth
    if (!natural) continue
    const scale = Math.max(0.78, Math.min(1, (contentRect.width - 2) / natural))
    const zoom = scale.toFixed(3)
    if (expr.style.zoom !== zoom) expr.style.zoom = zoom
  }
})

export function renderAnswer(container, text) {
  const formulas = []
  const markdown = protect(text.replace(/\r\n?/g, '\n').replace(/[\uE000\uE001]/g, ''), formulas)
  const fragment = DOMPurify.sanitize(marked.parse(markdown, { breaks: true }), {
    RETURN_DOM_FRAGMENT: true,
    ALLOWED_TAGS: [
      'p',
      'h1',
      'h2',
      'h3',
      'h4',
      'b',
      'strong',
      'i',
      'em',
      'ul',
      'ol',
      'li',
      'br',
      'pre',
      'code',
      'table',
      'tr',
      'th',
      'td',
      'thead',
      'tbody',
      'blockquote',
      'hr',
      'sup',
      'sub',
    ],
    ALLOWED_ATTR: [],
  })
  if (formulas.length) {
    const walker = document.createTreeWalker(fragment, NodeFilter.SHOW_TEXT)
    const nodes = []
    while (walker.nextNode())
      if (walker.currentNode.data.includes('\uE000')) nodes.push(walker.currentNode)
    for (const node of nodes) {
      const parts = node.data.split(/\uE000(\d+)\uE001/g)
      node.replaceWith(
        ...parts.map((part, i) => (i % 2 && formulas[part] ? formula(formulas[part]) : part)),
      )
    }
  }
  container.replaceChildren(fragment)
  for (const block of container.querySelectorAll('.math-block')) {
    if (block.previousSibling?.nodeName === 'BR') block.previousSibling.remove()
    if (block.nextSibling?.nodeName === 'BR') block.nextSibling.remove()
    widths.observe(block)
  }
}

export function clearMath(scope) {
  for (const block of scope.querySelectorAll('.math-block')) widths.unobserve(block)
}
