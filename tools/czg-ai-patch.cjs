'use strict'

const fs = require('node:fs')
const Module = require('node:module')

const originalLoader = Module._extensions['.js']

Module._extensions['.js'] = function (module, filename) {
    const normalized = filename.replace(/\\/g, '/')
    if (!normalized.endsWith('/czg/lib/main.js')) {
        return originalLoader(module, filename)
    }

    let source = fs.readFileSync(filename, 'utf8')
    const before = source

    source = source.replace(
        /e\.useAI&&o\[0\]\.choices\.push\(\{key:"m"/g,
        '(e.useAI||(process.env.CZG_AI_MODIFY==="1"&&!e.__czgAiModifyUsed))&&o[0].choices.push({key:"m"'
    )
    source = source.replace(
        /e\.defaultType=t\.type,e\.defaultSubject=t\.subject;let i=([A-Za-z_$][\w$]*)\(e,r\);/g,
        'e.defaultType=t.type,e.defaultSubject=t.subject||e.defaultSubject||process.env.CZG_SUBJECT||"";e.__czgAiModifyUsed=!0;e.skipQuestions=(e.skipQuestions||[]).filter(q=>!["subject","body","footerPrefix","footer"].includes(q));let i=$1(e,r);'
    )
    source = source.replace(
        /i\.shift\(\);let o=2;i=\[i\[o\],\.\.\.i\.slice\(0,o\),\.\.\.i\.slice\(o\+1\)\]/g,
        'if(i[0]&&i[0].name==="type")i.shift();let o=i.findIndex(q=>q.name==="subject");if(o>0)i=[i[o],...i.slice(0,o),...i.slice(o+1)]'
    )

    if (process.env.CZG_AI_DEBUG === '1') {
        const status = source === before ? 'no match' : 'patched'
        console.error(`[czg-ai-patch] ${status}: ${filename}`)
    }

    module._compile(source, filename)
}
