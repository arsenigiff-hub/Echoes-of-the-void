extends RefCounted
## Optional flight records on the ship's existing navigation glass.
const DATA_PATH := "res://data/nav_buffer_records.json"
var records: Array = []
var flow: Node
var _opened := false
var _selected := 0
var _read: Array[String] = []

func configure(owner: Node) -> void:
    flow=owner
    var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
    if parsed is Dictionary and parsed.get("records") is Array: records=parsed.records
    else: push_error("Navigation buffer records are missing or invalid")

func available() -> bool:
    if flow == null or bool(flow.get("cinematic")) or not bool(flow.get("ship").get("powered")): return false
    var stage := int(flow.get("stage"))
    if stage < 6 or stage == 9 or stage == 11: return false
    var late: Node = flow.get("late_story")
    if late != null and bool(late.get("active")):
        var phase := int(late.get("stage"))
        if phase == 3 or phase == 5 or phase >= 9: return false
    return true

func unlocked(index: int) -> bool:
    if index == 0: return bool(flow.get("packet_received")) or int(flow.get("stage")) >= 3
    if index == 1: return int(flow.get("stage")) >= 6
    var late: Node = flow.get("late_story")
    return late != null and bool(late.get("active")) and int(late.get("stage")) >= 7

func is_open() -> bool:
    return _opened and available() and str(flow.get("mode")) == "nav"

func accepts_key(key: String) -> bool:
    if not available() or str(flow.get("mode")) != "nav": return false
    return key in ["0","1","2","3","back"] or is_open()

func handle_key(key: String) -> bool:
    if not accepts_key(key): return false
    if not _opened:
        if key == "0": _opened=true;_selected=0;render()
        return true
    if key == "back":
        if _selected>0: _selected=0;render()
        else: close()
    elif key == "0": _selected=0;render()
    elif key in ["1","2","3"]:
        var index := key.to_int()-1
        if unlocked(index):
            _selected=index+1
            var id := str(records[index].id)
            if not _read.has(id):
                _read.append(id)
                flow.call("save_checkpoint")
        render()
    return true

func decorate() -> void:
    if not available() or is_open(): return
    var label: Label = flow.get("ui").get("nav_values")
    var footer := "0: БОРТОВОЙ БУФЕР"
    if not label.text.ends_with(footer): label.text += "\n\n"+footer

func render() -> void:
    if not is_open(): return
    var lines := PackedStringArray()
    var title := "БОРТОВОЙ БУФЕР"
    if _selected == 0:
        for i in records.size():
            var record: Dictionary = records[i]
            var row := "%d  %s%s" % [i+1,record.title," *" if not _read.has(str(record.id)) else ""] if unlocked(i) else "%d  НЕТ ДАННЫХ" % [i+1]
            lines.append(row)
        lines.append("* НЕ ПРОЧИТАНО")
        lines.append("1/2/3: ЧИТАТЬ · BACK: НАЗАД")
    else:
        var record: Dictionary = records[_selected-1]
        title=str(record.title)
        lines=PackedStringArray(record.lines)
        lines.append("")
        lines.append("BACK: К СПИСКУ · E: ВЫЙТИ")
    flow.get("ui").call("set_story_readout",title,lines)

func close() -> void:
    var was_open := _opened
    _opened=false
    _selected=0
    if was_open and flow != null: flow.call("_refresh_delayed_readout")

func get_state() -> Dictionary:
    return {"version":1,"read":_read.duplicate()}

func restore_state(state: Dictionary) -> void:
    _opened=false
    _selected=0
    _read.clear()
    for value in state.get("read",[]):
        for record in records:
            if str(value)==str(record.id) and not _read.has(str(value)): _read.append(str(value))
