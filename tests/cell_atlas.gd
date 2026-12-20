extends "course_driver.gd"
## Content audit. This deliberately does NOT move the game capsule.
## For every compatible pair use true joint samples and the existing pose
## bridge, on a common origin. Controller tests provide separate evidence.
const Scan=preload("res://library/cells/compatibility.gd")
const Parts=preload("res://library/cells/part_library.gd")
const Stamp=preload("cell_stamp.gd")
var export:Dictionary={}
var total:=0

func real_course():
    a.choices.company()
    start(1,"cell_sweep",false)
    var cells=a.choices.cells
    var catalog:Dictionary=cells.library.parts
    var scan:=Scan.new(a._anim,a._sole)
    var samples:={}
    for part in catalog.values():
        var asset:Animation=a._anim.get_animation(part.clip)
        expect(part.limit-part.first>=Scan.FRAMES and part.limit-1<=roundi(asset.length*60.),"采样窗口超出源动画 "+part.id)
        samples[part.id]=scan.measure_part(part)
        if samples[part.id].is_empty():
            expect(false,"不能测量片段 "+part.id)
            return
    var here:={}
    var pairs:=[]
    for left in catalog.values():
        for right in catalog.values():
            var result:=Parts.abut(cells,left.id,right.id)
            var row:={"from":left.id,"to":right.id,"result":result}
            if result=="candidate":
                row.merge(scan.join(left,right))
                expect(row.intervals==Scan.FRAMES and is_finite(row.degrees) and is_finite(row.pelvis_mps),"接缝取样中断")
                if not row.flags.is_empty():row.result="adapt"
            here[row.result]=here.get(row.result,0)+1
            pairs.append(row)
    expect(pairs.size()==catalog.size()*catalog.size(),"矩阵缺项")
    total+=pairs.size()
    export[id]={"ports":samples,"pairs":pairs,"counts":here}
    print("CELL_MATRIX ",id," sources=",scan.bank.size()," units=",catalog.size()," tested=",pairs.size()," ",here," errors=",errors)
    if id=="man" and not errors:
        DirAccess.make_dir_recursive_absolute(folder)
        var result:=FileAccess.open(folder+"/cell_ports.json",FileAccess.WRITE)
        result.store_string(JSON.stringify({"schema":1,"hz":60,"stamp":Stamp.describe(a),"window":Scan.FRAMES,"parts":catalog,"rigs":export}))
        result.close()
        print("CELL_MATRIX_OK tested=",total)
    # Restore the player before the next rig binds its own animation bank.
    a.reset_player(1)
