#!/usr/bin/env node
/**
 * A sample of JavaScript, for the tests.
 */
import fs, { readFile as read } from 'node:fs';
import * as path from "node:path";
import data from './data.json' with { type: 'json' };

// Every kind of value
const LIMIT = 0xff_ff;
let price = 12.5e3, big = 10n, nothing = null, missing = undefined;
const pattern = /^(?<year>\d{4})-[a-z\-]+?$/giu;
const message = `Hello, ${user.name ?? 'you'}!\n`;
const escaped = 'It\'s \u{1F600}';

export default class Order extends Base {
    static #count = 0;
    total = 0;

    constructor({ id, lines = [], ...rest }, [first, second], callback = () => {}) {
        super(id);
        this.lines = lines;
        Order.#count++;
    }

    get size() {
        return this.lines.length;
    }

    async *each(limit) {
        for await (const [key, line] of this.lines.entries()) {
            if (key >= limit || !line?.isOpen) {
                continue;
            }
            yield line;
        }
    }
}

const add = (left, right) => left + right;
const settings = {
    name: 'Transom',
    'quoted key': true,
    [computed]: false,
    save() {},
    load: async (file) => await read(file, 'utf8'),
};

function* numbers(start, ...others) {
    outer: while (start < LIMIT) {
        switch (typeof start) {
            case 'number':
                start **= 2;
                break outer;
            default:
                throw new TypeError(`No ${start}`);
        }
    }
}

try {
    delete settings.name;
} catch (error) {
    console.error(error instanceof Error, Math.max(1, 2), isNaN(NaN));
} finally {
    debugger;
}

const style = css`
    .order { color: ${color}; }
`;
const view = <Panel.Body title="Orders" {...rest} onClick={() => add(1, 2)}>&nbsp;{total}</Panel.Body>;
