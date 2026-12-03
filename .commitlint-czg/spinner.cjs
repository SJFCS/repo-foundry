'use strict'

const DEFAULT_FRAMES = ['⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏']
const DEFAULT_INTERVAL = 80
const SUCCESS_MARK = '✔'
const FAILURE_MARK = '✖'
const GREEN = '\x1b[32m'
const RED = '\x1b[31m'
const RESET = '\x1b[0m'

function spinnerEnabled(stream, env) {
    return (
        Boolean(stream && stream.isTTY) &&
        String(env.TERM || '').toLowerCase() !== 'dumb' &&
        env.CZG_NO_SPINNER !== '1'
    )
}

function formatStatus(mark, color, message, stream, env) {
    const useColor =
        Boolean(stream && stream.isTTY) &&
        String(env.TERM || '').toLowerCase() !== 'dumb' &&
        !Object.prototype.hasOwnProperty.call(env, 'NO_COLOR')

    return useColor
        ? `${color}${mark}${RESET} ${message}`
        : `${mark} ${message}`
}

function createSpinner(message, options = {}) {
    const stream = options.stream || process.stderr
    const env = options.env || process.env
    const frames = options.frames || DEFAULT_FRAMES
    const enabled = spinnerEnabled(stream, env)
    let timer = null
    let frame = 0
    let stopped = false

    if (enabled) {
        const draw = () => {
            stream.write(`\r\x1b[K${frames[frame]} ${message}`)
            frame = (frame + 1) % frames.length
        }
        draw()
        timer = setInterval(draw, options.interval ?? DEFAULT_INTERVAL)
        timer.unref?.()
    } else {
        stream.write(`${message}\n`)
    }

    const finish = (mark, color, message) => {
        if (stopped) return
        stopped = true
        if (timer) clearInterval(timer)
        if (enabled) stream.write('\r\x1b[K')
        if (message) {
            stream.write(`${formatStatus(mark, color, message, stream, env)}\n`)
        }
    }

    return {
        stop(doneMessage = '') {
            finish(SUCCESS_MARK, GREEN, doneMessage)
        },
        fail(failureMessage = '执行失败') {
            finish(FAILURE_MARK, RED, failureMessage)
        },
    }
}

module.exports = {
    DEFAULT_FRAMES,
    createSpinner,
    spinnerEnabled,
}
