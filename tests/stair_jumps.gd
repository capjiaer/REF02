extends "course_driver.gd"
## Exercise ordinary Space and W separately from F traversal. Include
## input on the transfer tick before a physical floor contact is reported.
var toes:=0
var launches:=0
var grounded_runs:=0
var slowest:=0.
var tries:=0
var top_runs:=0
var prefix:=""

func stride_to(step:int,sprint:bool) -> void:
    for n in roundi(hz*5.):
        tick(0,-1,sprint)
        if a.surfaces.stairs.count>=step:return
    expect(false,"没有走到第 %d 级"%step)

func jump(sprint:bool,forward:=-1) -> float:
    launches+=1
    var y:float=a.position.y
    var first:=-1
    var peak:=y
    var assisted:=false
    for n in roundi(hz*1.5):
        tick(KEY_SPACE if n==0 else 0,forward,sprint)
        if a.surfaces.active or a.practice.active:assisted=true
        peak=maxf(peak,a.position.y)
        if first<0 and a.velocity.y>2. and a.position.y-y>.015:first=n
        if first>=0 and a.is_on_floor() and a.velocity.y<=0.:break
    expect(first>=0 and first*dt<=a.PRELOAD_TIME+dt+.002,"吞跳或延误 %s 帧"%first)
    slowest=maxf(slowest,first*dt)
    expect(not assisted and a.is_on_floor() and peak-y>.40,"普通跳错误接入攀爬、未着地或高度异常")
    return a.position.y

func transfers():
    for s in [false,true]:
        for count in range(1,5):
            for delay in [0.,.05,.10]:
                start(10,prefix+"edge_%d_%d_%.2f"%[count,int(s),delay],false)
                stride_to(count,s)
                hold(delay,-1,s)
                if a.surfaces.stairs.supported and not a.is_on_floor():toes+=1
                tries+=1
                jump(s)

func slope():
    start(6,prefix+"slope",false)
    for n in hz*5:
        tick(0,-1)
        if a.position.z<=-5.68:break
    expect(a.position.z<=-5.68 and a.position.y>1.25,"坡顶前")
    expect(absf(jump(false)-1.6)<.025,"斜坡跳上平台")
    start(11,prefix+"too_high",false)
    hold(.52,-1,true)
    expect(jump(true)<.03,"普通跳穿过 1.60 米高台")
    start(14,prefix+"neutral",false)
    var origin:Vector3=a.position
    jump(false,0)
    expect(a.position.distance_to(origin)<.01,"无方向的原地跳被自动带上台阶")

func route():
    for s in [false,true]:
        var suffix:="sprint" if s else "walk"
        start(10,prefix+"stairs_"+suffix)
        stride_to(4,s)
        hold(.20 if s else .46,-1,s)
        expect(a.is_on_floor() and absf(a.position.y-1.6)<.02 and a.position.x<8.8 and a.surfaces.stairs.count==4 and not a.surfaces.active,"没有连续上到坡顶")
        grounded_runs+=1
        start(10,prefix+"last_"+suffix)
        # Isolate the jump from the last blue-grey tread (1.26 m).
        a.position=Vector3(9.95,1.261,-8.50)
        hold(.12)
        var landed:=jump(s)
        expect(absf(landed-1.60)<.025 and a.position.x<8.80,"最后一级跳上平台")
        hold(.24)
        start(14,prefix+"high_"+suffix)
        hold(.62,-1,s)
        expect(absf(a.position.y-.60)<.02,"自动跨过过高的台阶")
        expect(jump(s)>=1.175,"贴紧 60 厘米台阶起跳")
        hold(.24)
        start(12,prefix+"side_"+suffix)
        var y:=jump(s)
        expect((y<.02 if a.fit.height<1.30 else absf(y-.84)<.025),"侧面 84 厘米平台")
        hold(.24)
    start(14,prefix+"series")
    for num in range(2,6):
        if num>2:hold(.56,-1)
        var y:=jump(false)
        expect(absf(y-num*.6)<.025,"连续跳上第 %d 级"%num)
    # The last white tread ends before the green rim. The next landing
    # is 68 cm higher, on the side of the climbing wall, across a gap.
    hold(.56,-1)
    expect(absf(jump(false)-3.68)<.025 and a.position.x> -9.30,"白阶跳到绿边墙顶")
    hold(.30)
    expect(a.is_on_floor() and absf(a.position.y-3.68)<.025,"墙顶站稳")
    start(10,prefix+"edge")
    a.position=Vector3(9.95,1.261,-8.50)
    hold(.12)
    stride_to(1,false)
    expect(a.surfaces.stairs.supported,"最后一级前脚承重")
    expect(absf(jump(false)-1.6)<.025,"前脚刚踩上最后一级就跳")
    hold(.24)
    stop()

# Isolate each input from the approach. Every successful run has to
# put the character on top, not simply start a clip near the wall.
func summit():
    for mode in ["sprint","late","ground","air","flip"]:
        for yaw in [0.,.27,-.30]:
            start(a.Office.SUMMIT,prefix+"top_"+mode+"_"+str(yaw),false)
            a._yaw+=yaw
            a._facing=Vector3.FORWARD.rotated(Vector3.UP,a._yaw)
            hold(.14)
            var sprint:bool=mode=="sprint"
            if sprint:hold(.16,-1,true)
            elif mode=="ground":hold(.52,-1)
            seen.clear()
            var entered:=false
            var assisted:=false
            var button:=KEY_Q if mode=="flip" else (KEY_F if mode=="ground" else KEY_SPACE)
            for n in roundi(hz*1.7):
                var k:=button if n==0 else 0
                if mode=="air" and n==roundi(.225*hz):k=KEY_F
                var wait_for_w:bool=mode=="late" and n<roundi(.06*hz)
                tick(k,0 if wait_for_w or mode=="ground" else -1,sprint)
                assisted=assisted or a.surfaces.active
                if not a.is_on_floor() or a._action!=&"":entered=true
                if entered and a.is_on_floor() and a._action==&"" and a.velocity.y<.1:break
            expect(assisted==(mode in ["ground","air"]) and not a.practice.active,"侧面误接攀岩或吞掉 F")
            if mode=="flip":expect("ref_043" in seen or "ref_043_r" in seen,"未执行前空翻")
            if mode=="air":expect("ref_017" in seen,"空中 F 未先起跳")
            expect(entered and a.is_on_floor() and a.position.x> -9.30 and absf(a.position.y-3.68)<.025,"绿边墙顶未落稳")
            top_runs+=1

func real_course():
    a.choices.company()
    a.footwork.enabled=true
    for h in a.fit.sizing.heights:
        prefix="t%d_"%roundi(100.*h)
        start(1,prefix+"setup",false)
        hold(.1)
        expect(a.fit.set_at_rest(a,h),"无法设置身高")
        route()
        summit()
        slope()
        if "short" not in OS.get_cmdline_user_args():transfers()
        print("STAIR_HEIGHT ",id," ",prefix," checks=",checks," errors=",errors)
    if id=="man":
        if not "short" in OS.get_cmdline_user_args():
            expect(tries==360 and toes>=120 and launches==585 and grounded_runs==30 and top_runs==225,"台阶用例遗漏")
        print("STAIR_RESULT hz=%d jumps=%d edge=%d toe=%d walks=%d summit=%d slowest=%.3fs errors=%d"%[
                hz,launches,tries,toes,grounded_runs,top_runs,slowest,errors])
