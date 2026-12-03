#!/usr/bin/env node

import { execFileSync } from 'node:child_process'
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs'
import { dirname, relative, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT_DIR = resolve(dirname(fileURLToPath(import.meta.url)), '../..')
const DEFAULT_CONFIG = resolve(ROOT_DIR, 'cliff.toml')
const DEFAULT_TEMPLATE = resolve(ROOT_DIR, 'CHANGELOG/assets/templates/release-stats.svg')

function printHelp() {
    console.log(`Usage:
  .report-foundry/changelog/changelog-stats.mjs --latest [options]
  .report-foundry/changelog/changelog-stats.mjs --tag v1.2.3 --range v1.2.2..v1.2.3 [options]

Options:
  --latest            Use the latest tagged release
  --unreleased        Use commits after the latest tag
  --tag <tag>         Override the version used in the SVG
  --range <range>     Git range passed to git-cliff (for example v1.2.2..v1.2.3)
  --config <path>     git-cliff config (default: cliff.toml)
  --template <path>   SVG template (default: CHANGELOG/assets/templates/release-stats.svg)
  --output <path>     Output SVG (default: CHANGELOG/assets/stats/CHANGELOG-<version>.svg)
  --embed <path>      Insert or refresh the stats card in a CHANGELOG Markdown file
  --online            Allow git-cliff to query the remote provider
  -h, --help          Show this help
`)
}

function readArgs(argv) {
    const options = {
        config: DEFAULT_CONFIG,
        embed: '',
        latest: false,
        online: false,
        output: '',
        range: '',
        tag: '',
        template: DEFAULT_TEMPLATE,
        unreleased: false,
    }

    for (let index = 0; index < argv.length; index += 1) {
        const arg = argv[index]
        const nextValue = () => {
            const value = argv[index + 1]
            if (!value || value.startsWith('--')) {
                throw new Error(`Missing value for ${arg}`)
            }
            index += 1
            return value
        }

        switch (arg) {
            case '--latest':
                options.latest = true
                break
            case '--unreleased':
                options.unreleased = true
                break
            case '--online':
                options.online = true
                break
            case '--tag':
                options.tag = nextValue()
                break
            case '--range':
                options.range = nextValue()
                break
            case '--config':
                options.config = resolve(ROOT_DIR, nextValue())
                break
            case '--template':
                options.template = resolve(ROOT_DIR, nextValue())
                break
            case '--output':
                options.output = resolve(ROOT_DIR, nextValue())
                break
            case '--embed':
                options.embed = resolve(ROOT_DIR, nextValue())
                break
            case '-h':
            case '--help': {
                printHelp()
                process.exit(0)
                break
            }
            default:
                throw new Error(`Unknown argument: ${arg}`)
        }
    }

    if (options.latest && options.unreleased) {
        throw new Error('--latest and --unreleased cannot be used together')
    }
    if (!options.latest && !options.unreleased && !options.range) {
        throw new Error('Choose --latest, --unreleased, or provide --range')
    }
    if (options.config && !existsSync(options.config)) {
        throw new Error(`Config not found: ${options.config}`)
    }
    if (!existsSync(options.template)) {
        throw new Error(`Template not found: ${options.template}`)
    }

    return options
}

function repositoryUrl() {
    let remote = process.env.CHANGELOG_REPO?.trim() || ''
    if (!remote) {
        remote = execFileSync('git', ['remote', 'get-url', 'origin'], {
            cwd: ROOT_DIR,
            encoding: 'utf8',
        }).trim()
    }

    const scpMatch = remote.match(/^git@github\.com:(.+?)(?:\.git)?$/)
    if (scpMatch) {
        return `https://github.com/${scpMatch[1].replace(/\.git$/, '')}`
    }

    const httpMatch = remote.match(/^https:\/\/github\.com\/(.+?)(?:\.git)?$/)
    if (httpMatch) {
        return `https://github.com/${httpMatch[1].replace(/\.git$/, '')}`
    }

    return remote.replace(/\/$/, '').replace(/\.git$/, '')
}

function loadContext(options) {
    const args = ['--context', '--config', options.config]

    if (!options.online) {
        args.push('--offline')
    }
    if (options.latest) {
        args.push('--latest')
    } else {
        if (options.unreleased) {
            args.push('--unreleased')
        }
        if (options.tag) {
            args.push('--tag', options.tag)
        }
    }
    if (options.range) {
        args.push(options.range)
    }

    let output
    try {
        output = execFileSync('git-cliff', args, {
            cwd: ROOT_DIR,
            encoding: 'utf8',
            stdio: ['ignore', 'pipe', 'pipe'],
        })
    } catch (error) {
        const stderr = error.stderr?.toString().trim()
        if (stderr) {
            console.error(stderr)
        }
        throw new Error('git-cliff could not produce a changelog context')
    }

    const context = JSON.parse(output)
    if (!Array.isArray(context) || context.length === 0) {
        throw new Error('git-cliff returned an empty changelog context')
    }
    return context[0]
}

function escapeXml(value) {
    return String(value)
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;')
}

function formatNumber(value) {
    return new Intl.NumberFormat('en-US').format(value)
}

function formatSigned(value) {
    if (value > 0) return `+${formatNumber(value)}`
    if (value < 0) return `−${formatNumber(Math.abs(value))}`
    return '0'
}

function cleanGroupName(value) {
    const label = String(value ?? 'Other')
        .replace(/^(?:\p{Extended_Pictographic}|\uFE0F|\s)+/u, '')
        .replace(/\s+/g, ' ')
        .trim()
    return label || 'Other'
}

function groupColor(label) {
    if (/feature/i.test(label)) return '#22d3ee'
    if (/fix|bug/i.test(label)) return '#fb7185'
    if (/doc/i.test(label)) return '#a78bfa'
    if (/refactor|refactoring/i.test(label)) return '#60a5fa'
    if (/perf/i.test(label)) return '#fbbf24'
    if (/test/i.test(label)) return '#34d399'
    if (/security/i.test(label)) return '#f97316'
    if (/revert/i.test(label)) return '#f472b6'
    if (/chore|misc/i.test(label)) return '#64748b'
    if (/^other$/i.test(label)) return '#cbd5e1'
    return '#94a3b8'
}

function truncate(value, length) {
    return value.length > length ? `${value.slice(0, length - 1)}…` : value
}

function legendLabel(label) {
    if (/bug|fix/i.test(label)) return 'Fixes'
    if (/doc/i.test(label)) return 'Docs'
    if (/feature/i.test(label)) return 'Features'
    if (/refactor/i.test(label)) return 'Refactor'
    if (/chore|misc/i.test(label)) return 'Chores'
    if (/test/i.test(label)) return 'Tests'
    if (/perf/i.test(label)) return 'Perf'
    return truncate(label, 12)
}

function releaseStatus(displayVersion, breaking) {
    if (breaking) return { color: '#fb7185', label: 'BREAKING' }
    if (/-/.test(displayVersion)) return { color: '#fbbf24', label: 'PRE-RELEASE' }
    return { color: '#34d399', label: 'STABLE' }
}

function statusLayout(label) {
    const rightEdge = 1146
    const horizontalPadding = 18
    const textStart = 30
    const glyphWidth = 10 * 0.602
    const letterSpacing = 1.35
    const textWidth = label.length * glyphWidth + Math.max(0, label.length - 1) * letterSpacing
    const width = Math.ceil(textStart + textWidth + horizontalPadding)
    const x = rightEdge - width

    return {
        dotX: x + 18,
        textX: x + textStart,
        width,
        x,
    }
}

function churnLayout(stats) {
    const startX = 810
    const rightEdge = 1130
    const groupGap = 12
    const netLabelWidth = 26
    const slashGap = 5
    const valueFontSize = 22
    const netScale = 0.85
    const glyphRatio = 0.602
    const additions = `+${formatNumber(stats.additions)}`
    const deletions = `−${formatNumber(stats.deletions)}`
    const net = formatSigned(stats.net)
    const textWidth = (value, fontSize) => [...value].length * fontSize * glyphRatio
    const available = rightEdge - startX - slashGap * 2 - netLabelWidth - groupGap
    const scaledGlyphWidth =
        textWidth(additions, valueFontSize) +
        textWidth('/', valueFontSize) +
        textWidth(deletions, valueFontSize) +
        textWidth(net, valueFontSize * netScale)
    const scale = Math.min(1, available / scaledGlyphWidth)
    const valueSize = valueFontSize * scale
    const additionsWidth = textWidth(additions, valueSize)
    const slashWidth = textWidth('/', valueSize)
    const slashX = startX + additionsWidth + slashGap
    const deletionsX = slashX + slashWidth + slashGap

    return {
        deletionsX: deletionsX.toFixed(2),
        netFontSize: (valueSize * netScale).toFixed(2),
        slashFontSize: (valueSize * 0.82).toFixed(2),
        slashX: slashX.toFixed(2),
        valueFontSize: valueSize.toFixed(2),
    }
}

function renderChurnBar(stats) {
    const additions = stats.additions
    const deletions = stats.deletions
    const total = additions + deletions
    const barWidth = 320
    const gap = additions > 0 && deletions > 0 ? 2 : 0

    if (total === 0) {
        return '<rect x="810" y="336" width="320" height="5" fill="#30363d"/>'
    }

    const fillWidth = barWidth - gap
    const additionsWidth = fillWidth * (additions / total)
    const deletionsWidth = fillWidth - additionsWidth
    const segments = []

    if (additions > 0) {
        segments.push(
            `<rect x="810" y="336" width="${additionsWidth.toFixed(2)}" height="5" fill="#3fb950"/>`,
        )
    }
    if (deletions > 0) {
        segments.push(
            `<rect x="${(810 + additionsWidth + gap).toFixed(2)}" y="336" width="${deletionsWidth.toFixed(2)}" height="5" fill="#f85149"/>`,
        )
    }

    return segments.join('')
}

function churnPercentages(stats) {
    const total = stats.additions + stats.deletions
    const additions = total ? (stats.additions / total) * 100 : 0
    const deletions = total ? 100 - additions : 0
    const deletionsLabel = `${deletions.toFixed(1)}% deletions`
    const glyphRatio = 0.52
    const fontSize = 8.5
    const dotGap = 7
    const deletionsDotX = 1130 - [...deletionsLabel].length * fontSize * glyphRatio - dotGap

    return {
        additions: `${additions.toFixed(1)}% additions`,
        deletions: deletionsLabel,
        deletionsDotX: deletionsDotX.toFixed(2),
    }
}

function formatDuration(value, unit) {
    return `${value} ${unit}${value === 1 ? '' : 's'}`
}

function releaseWindow(statistics, release, timestamp) {
    const days = statistics.days_passed_since_last_release ?? statistics.commits_timespan ?? 0
    const previousTimestamp = release.previous?.timestamp
    if (previousTimestamp && timestamp >= previousTimestamp) {
        const elapsed = timestamp - previousTimestamp
        if (elapsed >= 24 * 60 * 60) {
            return formatDuration(days || Math.ceil(elapsed / (24 * 60 * 60)), 'day')
        }

        const minutes = Math.round(elapsed / 60)
        if (minutes < 60) {
            return formatDuration(Math.max(1, minutes), 'minute')
        }

        return formatDuration(Math.round(elapsed / (60 * 60)), 'hour')
    }

    return days > 0 ? formatDuration(days, 'day') : 'same day'
}

function collectStats(release, options) {
    const commits = release.commits ?? []
    const statistics = release.statistics ?? {}
    const groups = new Map()
    const contributors = new Set()
    const issueRefs = new Set()

    for (const commit of commits) {
        const label = cleanGroupName(commit.group)
        groups.set(label, (groups.get(label) ?? 0) + 1)

        const contributor =
            commit.github?.username || commit.author?.email || commit.author?.name || 'unknown'
        contributors.add(contributor)

        for (const link of commit.links ?? []) {
            const match = String(link.href ?? link.text ?? '').match(/(?:issues\/|#)(\d+)/)
            issueRefs.add(match?.[1] ?? link.href ?? link.text)
        }
    }

    const groupRows = [...groups.entries()]
        .map(([label, count]) => ({ count, label }))
        .sort((left, right) => right.count - left.count || left.label.localeCompare(right.label))
    const breaking = commits.filter((commit) => commit.breaking).length
    const additions = commits.reduce(
        (total, commit) => total + (commit.statistics?.additions ?? 0),
        0,
    )
    const deletions = commits.reduce(
        (total, commit) => total + (commit.statistics?.deletions ?? 0),
        0,
    )
    const net = additions - deletions
    const files = commits.reduce(
        (total, commit) => total + (commit.statistics?.files_changed ?? 0),
        0,
    )
    const conventional = commits.filter((commit) => commit.conventional).length
    const conventionalPercent = commits.length
        ? Math.round((conventional / commits.length) * 100)
        : 0
    const timestamp = release.timestamp ? new Date(release.timestamp * 1000) : new Date()
    const releaseDate = timestamp.toISOString().slice(0, 10)
    const previousVersion = release.previous?.version ?? ''
    const isUnreleased = options.unreleased || !release.version
    const displayVersion = options.tag || release.version || 'Unreleased'
    const normalizedVersion = isUnreleased ? 'unreleased' : displayVersion.replace(/^v/, '')
    const status = releaseStatus(displayVersion, breaking)
    const windowText = releaseWindow(statistics, release, timestamp.getTime() / 1000)

    return {
        additions,
        breaking,
        commits: statistics.commit_count ?? commits.length,
        conventionalPercent,
        contributors: contributors.size,
        deletions,
        displayVersion,
        files,
        groupRows,
        isUnreleased,
        issueRefs: issueRefs.size,
        net,
        normalizedVersion,
        previousVersion,
        releaseDate,
        status,
        windowText,
    }
}

function renderComposition(groups) {
    const total = groups.reduce((sum, group) => sum + group.count, 0)
    const barWidth = 688

    if (total === 0) {
        return {
            bar: '<rect x="70" y="314" width="688" height="12" fill="#334155"/>',
            legend: '<circle cx="74" cy="341" r="3.5" fill="#64748b"/><text x="85" y="345" fill="#94a3b8" font-size="10.5">no commits</text>',
        }
    }

    const visibleGroups =
        groups.length <= 7
            ? groups
            : [
                  ...groups.slice(0, 6),
                  {
                      count: groups.slice(6).reduce((sum, group) => sum + group.count, 0),
                      label: 'Other',
                  },
              ]

    let offset = 0
    const segments = visibleGroups
        .map((group) => {
            const width = (group.count / total) * barWidth
            const x = 70 + offset
            offset += width
            return `<g><title>${escapeXml(group.label)}: ${group.count} commits</title><rect x="${x.toFixed(2)}" y="314" width="${width.toFixed(2)}" height="12" fill="${groupColor(group.label)}"/></g>`
        })
        .join('')

    const legendGroups = groups.slice(0, groups.length > 4 ? 3 : 4)
    const extraCount = groups
        .slice(legendGroups.length)
        .reduce((sum, group) => sum + group.count, 0)
    const legendItems = legendGroups.map((group, index) => {
        const x = 74 + index * 170
        return `<circle cx="${x}" cy="341" r="3.5" fill="${groupColor(group.label)}"/><text x="${x + 10}" y="345" fill="#94a3b8" font-size="9.5">${escapeXml(legendLabel(group.label))} ${group.count}</text>`
    })

    if (extraCount > 0) {
        const x = 74 + legendGroups.length * 170
        legendItems.push(
            `<circle cx="${x}" cy="341" r="3.5" fill="${groupColor('Other')}"/><text x="${x + 10}" y="345" fill="#94a3b8" font-size="9.5">+${extraCount} other</text>`,
        )
    }

    return { bar: segments, legend: legendItems.join('') }
}

function renderSvg(template, stats) {
    const composition = renderComposition(stats.groupRows)
    const churn = churnLayout(stats)
    const churnPercent = churnPercentages(stats)
    const repository = repositoryUrl()
    const repositoryDisplay = repository.replace(/^https?:\/\//, '').replace(/\.git$/, '')
    const statusLayoutValues = statusLayout(stats.status.label)
    const range = stats.isUnreleased
        ? stats.previousVersion
            ? `since ${stats.previousVersion}`
            : 'unreleased changes'
        : stats.previousVersion
          ? `${stats.previousVersion} → ${stats.displayVersion}`
          : 'initial release'
    const a11y = [
        `${stats.displayVersion} release statistics.`,
        `${stats.commits} commits from ${stats.contributors} contributors.`,
        `${stats.issueRefs} linked issues and ${stats.breaking} breaking changes.`,
        `${formatNumber(stats.additions)} additions and ${formatNumber(stats.deletions)} deletions across ${formatNumber(stats.files)} changed files.`,
    ].join(' ')
    const replacements = {
        A11Y_DESC: escapeXml(a11y),
        ADDITIONS: formatNumber(stats.additions),
        BREAKING: formatNumber(stats.breaking),
        BREAKING_COLOR: stats.breaking > 0 ? '#fb7185' : '#34d399',
        CHURN_ADDITIONS_PERCENT: churnPercent.additions,
        CHURN_BAR: renderChurnBar(stats),
        CHURN_DELETIONS_PERCENT: churnPercent.deletions,
        CHURN_DELETIONS_DOT_X: churnPercent.deletionsDotX,
        CHURN_DELETIONS_X: churn.deletionsX,
        CHURN_FILES_TEXT: `${formatNumber(stats.files)} ${stats.files === 1 ? 'file' : 'files'} changed`,
        CHURN_NET_FONT_SIZE: churn.netFontSize,
        CHURN_SLASH_FONT_SIZE: churn.slashFontSize,
        CHURN_SLASH_X: churn.slashX,
        CHURN_VALUE_FONT_SIZE: churn.valueFontSize,
        COMMITS: formatNumber(stats.commits),
        COMPOSITION_BAR: composition.bar,
        COMPOSITION_LEGEND: composition.legend,
        CONTRIBUTORS: formatNumber(stats.contributors),
        CONVENTIONAL: `${stats.conventionalPercent}%`,
        DAYS_TEXT: stats.windowText,
        DELETIONS: formatNumber(stats.deletions),
        ISSUES: formatNumber(stats.issueRefs),
        NET: formatSigned(stats.net),
        NET_COLOR: stats.net > 0 ? '#3fb950' : stats.net < 0 ? '#f85149' : '#8b949e',
        PREVIOUS_RANGE: escapeXml(range),
        RELEASE_DATE: escapeXml(stats.isUnreleased ? 'Unreleased' : stats.releaseDate),
        REPO_DISPLAY: escapeXml(repositoryDisplay),
        REPO_URL: escapeXml(repository),
        STATUS: stats.status.label,
        STATUS_BG: stats.breaking ? '#2a1620' : '#101f2a',
        STATUS_COLOR: stats.status.color,
        STATUS_DOT_X: statusLayoutValues.dotX,
        STATUS_TEXT_X: statusLayoutValues.textX,
        STATUS_WIDTH: statusLayoutValues.width,
        STATUS_X: statusLayoutValues.x,
        VERSION: escapeXml(stats.displayVersion),
    }

    return template.replace(/\{\{([A-Z0-9_]+)\}\}/g, (_, key) => {
        if (!(key in replacements)) {
            throw new Error(`Unknown template token: {{${key}}}`)
        }
        return replacements[key]
    })
}

function embedStats(markdownPath, stats) {
    if (!existsSync(markdownPath)) {
        throw new Error(`CHANGELOG not found: ${markdownPath}`)
    }
    if (stats.isUnreleased) {
        return false
    }

    const repo = repositoryUrl()
    if (!repo.startsWith('https://github.com/')) {
        throw new Error(`Unsupported GitHub repository URL: ${repo}`)
    }
    const rawRepo = repo.replace('https://github.com/', 'https://raw.githubusercontent.com/')
    const image = `[![Release statistics](${rawRepo}/main/CHANGELOG/assets/stats/CHANGELOG-${stats.normalizedVersion}.svg)](${repo}/releases/tag/${stats.displayVersion})`
    const lines = readFileSync(markdownPath, 'utf8').split('\n')
    const imageIndex = lines.findIndex((line) => line.startsWith('[![Release statistics]('))

    if (imageIndex >= 0) {
        if (lines[imageIndex] === image) {
            return false
        }
        lines[imageIndex] = image
    } else {
        const headingIndex = lines.findIndex((line) => line.startsWith('## ['))
        if (headingIndex < 0) {
            throw new Error(`Release heading not found in ${markdownPath}`)
        }
        lines.splice(headingIndex + 1, 0, '', image)
    }

    const temporary = `${markdownPath}.tmp`
    writeFileSync(temporary, lines.join('\n'), 'utf8')
    renameSync(temporary, markdownPath)
    return true
}

try {
    const options = readArgs(process.argv.slice(2))
    const release = loadContext(options)
    const stats = collectStats(release, options.tag, options)
    const output =
        options.output ||
        resolve(ROOT_DIR, `CHANGELOG/assets/stats/CHANGELOG-${stats.normalizedVersion}.svg`)
    const template = readFileSync(options.template, 'utf8')
    const svg = renderSvg(template, stats)

    if (/\{\{[A-Z0-9_]+\}\}/.test(svg)) {
        throw new Error('Unresolved template token left in SVG')
    }

    mkdirSync(dirname(output), { recursive: true })
    const temporary = `${output}.tmp`
    writeFileSync(temporary, svg, 'utf8')
    renameSync(temporary, output)
    console.log(`stats: ${relative(ROOT_DIR, output)}`)
    if (options.embed && embedStats(options.embed, stats)) {
        console.log(`embedded: ${relative(ROOT_DIR, options.embed)}`)
    }
} catch (error) {
    console.error(`error: ${error.message}`)
    process.exit(1)
}
