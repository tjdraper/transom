import type { Request, Response } from 'express';
import fs = require('node:fs');

/** What an order can be. */
export enum State {
    Open = 'open',
    Closed = 1 << 2,
    Unknown,
}

export interface Order<T extends object = {}> extends Base<T>, Named {
    readonly id: number;
    name?: string;
    lines: Array<Line | null>;
    [key: string]: unknown;
    save(options?: SaveOptions): Promise<void>;
    onChange: (event: Event) => void;
    new (id: number): Order<T>;
}

type Keys<T> = { readonly [K in keyof T]-?: T[K] extends infer U ? U : never };
type Route = `/orders/${string}`;
type Pair = [first: string, second?: number, ...rest: boolean[]];

declare module 'express' {
    export function route(path: string): Route;
}

namespace App.Models {
    export const LIMIT: number = 1_000;
}

@Injectable({ scope: 'request' })
export abstract class Repository<T> implements Store<T> {
    private static instance?: Repository<any>;
    #cache = new Map<string, T>();
    declare total: number;

    constructor(
        @Inject(DATABASE) private readonly database: Database,
        protected override limit = 10,
    ) {
        super();
    }

    abstract find(id: string): Promise<T | undefined>;

    public handle = async (request: Request): Promise<Response> => {
        const { id, ...rest } = request.body as Partial<T>;
        return this.#cache.get(id!)! satisfies T;
    };

    get size(): number {
        return this.#cache.size;
    }
}

function isOrder(value: unknown): value is Order {
    return typeof value === 'object' && value !== null && 'id' in value;
}

function check(this: Window, value: any): asserts value is string {
    if (value > App.Models.LIMIT) {
        throw new RangeError(`Too much: ${value}`);
    }
}

const query = /* language=SQL */ `SELECT id FROM orders WHERE id = ${id}`;
const unique: unique symbol = Symbol();
let point = <Point>{ x: 1, y: 2 };
