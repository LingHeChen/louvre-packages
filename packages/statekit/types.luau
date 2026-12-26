--!strict
local state = require("@sdk/state")
local task = require("@sdk/task")

export type Snapshot = { [string]: any }
export type Unsubscribe = () -> ()
export type Scope = {
    reset: (Scope) -> (),
    dispose: (Scope) -> (),
}
export type Context = {
    scope: Scope,
    state: <T>(Context, string, T, ((T) -> boolean)?) -> state.State<T>,
    computed: <T>(Context, () -> T) -> state.Computed<T>,
}
export type Store = {
    snapshot: (Store) -> Snapshot,
    revision: (Store) -> number,
    active: (Store) -> boolean,
    patch: (Store, Snapshot) -> (),
    reset: (Store) -> (),
    subscribe: (Store, (Snapshot, Snapshot?) -> (), boolean?) -> Unsubscribe,
    dispose: (Store) -> (),
}
export type Use<T> = (Scope?) -> (T & Store)
export type Storage = {
    get: (string, any?) -> task.Task<any>,
    set: (string, any) -> task.Task<boolean>,
    delete: (string) -> task.Task<boolean>,
}
export type Options = { key: string, fields: {string}?, version: number? }
export type Persistence = {
    busy: state.Computed<boolean>,
    load: (Persistence) -> task.Task<boolean>,
    save: (Persistence) -> task.Task<boolean>,
    clear: (Persistence) -> task.Task<boolean>,
}
return (nil :: any) :: {
    scope: (string?) -> Scope,
    define: <T>(string, (Context) -> T) -> Use<T>,
    persist: (Store, Storage, Options) -> Persistence,
}
