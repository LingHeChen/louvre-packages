"""Expected identities for conformance, consumer and SDK checks."""

LUAU = frozenset({"charts", "datagrid", "forms", "history", "icons", "jobs", "kit",
                  "query", "statekit", "testkit", "treeview"})
NATIVE = frozenset({"archive", "docx", "filekit", "pptx", "xlsx"})
EXAMPLES = frozenset({"checks", "documents", "files", "grid", "orders", "shared", "studio"})


def verify_catalog(packages):
    names = [p["name"] for p in packages]
    native = {p["name"] for p in packages if p.get("native")}
    if len(names) != len(set(names)) or set(names) != LUAU | NATIVE or native != NATIVE:
        raise RuntimeError(f"Unexpected package set: {sorted(names)}, native {sorted(native)}")
