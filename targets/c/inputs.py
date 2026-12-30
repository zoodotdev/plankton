"""Translate only replay requests to static C data. No JSON library in the runtime."""
import json
import sys


def string(value):
    if value is None:
        return "NULL"
    if "\0" in value:
        raise ValueError("Plankton C names cannot contain NUL")
    return '"' + "".join("\\%03o" % b for b in value.encode()) + '"'


def array(kind, values):
    if not values:
        return "NULL"
    return "(const " + kind + "[]){" + ",".join(values) + "}"


def entry(row):
    if "owner" in row:
        names = array("char *const", [*map(string, row["captures"]), "NULL"])
        return "{.name=%s,.owner=true,.captures=%s}" % (string(row["owner"]), names)
    return "{.name=%s,.handle=%d,.rank=PK_%s,.key=%s,.value=%d}" % (
        string(row["token"]), row["handle"], row["rank"].upper(),
        string(row["key"]), row["value"])


def splice(edit):
    rows = edit["insert"]
    return "{%d,%d,%s,%d}" % (edit["offset"], edit["remove"],
                               array("pk_entry", list(map(entry, rows))), len(rows))


with open(sys.argv[1], encoding="utf-8") as source:
    inputs = json.load(source)
if inputs["version"] != 1:
    raise ValueError("unsupported protocol")
print("static const test cases[] = {")
for width, *indices in inputs["cases"]:
    print("{%d,%s,%d}," % (width, array("size_t", list(map(str, indices))), len(indices)))
print("};\nstatic const pk_batch *const batches[] = {")
for batch in inputs["batches"]:
    if batch is None:
        print("NULL,")
    else:
        print("&(const pk_batch){%s,%d}," % (array("pk_splice", list(map(splice, batch))), len(batch)))
print("};")
