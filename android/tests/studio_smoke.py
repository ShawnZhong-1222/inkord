"""Run on a disposable Android emulator, never an existing user device."""
import pathlib, re, subprocess, time, json, xml.etree.ElementTree as ET
from PIL import Image
P=pathlib.Path('android-smoke');P.mkdir(exist_ok=True)
PKG='com.zhshly01.inkord'
def adb(*args, binary=False):
    return subprocess.check_output(['adb',*args], text=not binary, timeout=30)
def ui():
    adb('shell','uiautomator','dump','/sdcard/inkord-smoke.xml')
    return ET.fromstring(adb('shell','cat','/sdcard/inkord-smoke.xml'))
def nodes(label):
    return [n for n in ui().iter('node') if n.get('text')==label or n.get('content-desc')==label]
def wait_for(label, timeout=25):
    until=time.monotonic()+timeout
    while time.monotonic()<until:
        found=nodes(label)
        if found:return found[0]
        time.sleep(1)
    raise AssertionError('Missing UI: '+label)
def tap(label):
    n=wait_for(label)
    x1,y1,x2,y2=map(int,re.findall(r'\d+',n.get('bounds')))
    adb('shell','input','tap',str((x1+x2)//2),str((y1+y2)//2))
def snapshot(name):
    f=P/(name+'.png');f.write_bytes(adb('exec-out','screencap','-p',binary=True));return Image.open(f).convert('RGB')
def assert_scene(name):
    im=snapshot(name); w,h=im.size
    crop=im.crop((w//5,int(h*.13),w*4//5,int(h*.30)))
    # A completely blank WebView has only one or a handful of colours.
    cols=crop.resize((128,128),Image.Resampling.NEAREST).getcolors(maxcolors=16384)
    assert cols and len(cols)>28, f'{name}: blank scene ({len(cols) if cols else 0} colours)'
    print(name, 'distinct scene colours',len(cols),flush=True)
def room_back(label):
    tap(label);wait_for('返回工作室');snapshot('room-'+label);tap('返回工作室');wait_for('工作室顶栏')
def run():
    adb('logcat','-c')
    adb('shell','am','start','-W','-n',PKG+'/.MainActivity')
    wait_for('工作室顶栏')
    assert not nodes('墨序 · 工作室'), 'legacy title text still rendered'
    wait_for('工作室像素场景',45)
    assert_scene('live-light')
    assert len(nodes('设置')) == 1, 'duplicate settings entry'
    # v6.3.0: Home renders live Pixel Studio + inline editable chat composer on the same screen.
    def edit_node():
        return next(n for n in ui().iter('node') if n.get('class')=='android.widget.EditText')
    def tap_node(n):
        x1,y1,x2,y2=map(int,re.findall(r'\d+',n.get('bounds')))
        adb('shell','input','tap',str((x1+x2)//2),str((y1+y2)//2))
    assert any(n.get('class')=='android.widget.EditText' for n in ui().iter('node')), 'home missing inline chat composer'
    def keyboard_case(suffix):
        tap_node(edit_node())
        adb('shell','input','text','SyntheticDraft')
        time.sleep(1)
        n=edit_node(); box=list(map(int,re.findall(r'\d+',n.get('bounds'))))
        assert 'SyntheticDraft' in (n.get('text') or ''), 'draft not entered'
        assert 'mInputShown=true' in adb('shell','dumpsys','input_method'), 'IME did not open'
        bar=wait_for('发送')
        barbox=list(map(int,re.findall(r'\d+',bar.get('bounds'))))
        im=snapshot('studio-inline-keyboard-'+suffix)
        # Compact live studio stays mounted, and composer + send remain above the IME.
        wait_for('工作室像素场景')
        assert 0 < box[1] < box[3] < im.height*0.85, ('composer outside keyboard-safe viewport',box)
        assert 0 < barbox[1] < barbox[3] < im.height*0.85
        adb('shell','input','keyevent','KEYCODE_BACK')
        time.sleep(.5)
        wait_for('工作室顶栏')
        # Expand to fullscreen chat and collapse back while preserving draft.
        tap('全屏展开对话'); wait_for('显示工作室'); assert len(nodes('设置')) == 1
        assert 'SyntheticDraft' in (edit_node().get('text') or ''), 'expand lost draft'
        tap('显示工作室'); wait_for('工作室顶栏')
        assert_scene('agent-back-'+suffix)
        assert 'SyntheticDraft' in (edit_node().get('text') or ''), 'collapse lost draft'
        # clear only synthetic text
        tap_node(edit_node())
        adb('shell','input','keyevent','KEYCODE_MOVE_END')
        for _ in range(14): adb('shell','input','keyevent','KEYCODE_DEL')
        adb('shell','input','keyevent','KEYCODE_BACK')
        time.sleep(.5)
    keyboard_case('390')
    adb('shell','wm','size','640x1280');time.sleep(2)
    keyboard_case('320')
    adb('shell','wm','size','780x1688');time.sleep(2)
    assert len(nodes('设置')) == 1
    tap('设置');wait_for('全局设置')
    for _ in range(14):
        if nodes('连接中心'):break
        adb('shell','input','swipe','390','1450','390','350','350')
        time.sleep(.15)
    n=wait_for('连接中心')
    y2=int(re.findall(r'\d+',n.get('bounds'))[-1])
    im=snapshot('settings-bottom')
    assert y2 < im.height-36, 'last settings row is behind system navigation'
    tap('完成');wait_for('工作室顶栏')
    for label in ['今天','记账','知识库','小厨房']: room_back(label)
    # Studio day/night lighting now lives inside Global Settings.
    tap('设置');wait_for('全局设置');tap('夜晚');tap('完成');wait_for('工作室顶栏');assert_scene('native-night')
    tap('设置');wait_for('全局设置');tap('白天');tap('完成');wait_for('工作室顶栏');assert_scene('native-day')
    for label in ['今天','记账']: room_back(label)
    tap('设置');wait_for('全局设置');tap('自动');tap('完成');wait_for('工作室像素场景',45);assert_scene('native-auto-after-return')
    adb('shell','input','keyevent','KEYCODE_HOME');time.sleep(2)
    adb('shell','am','start','-W','-n',PKG+'/.MainActivity')
    wait_for('工作室顶栏');assert_scene('resume')
    adb('shell','cmd','uimode','night','yes');time.sleep(3)
    wait_for('工作室顶栏');assert_scene('live-dark')
    # Synthetic persisted recipe test. Debug-only run-as accesses only this
    # newly-installed disposable emulator app; no actual user records.
    def reset_vault(dishes):
        adb('shell','am','force-stop',PKG)
        raw=adb('exec-out','run-as',PKG,'cat','files/inkord-v5-vault.json')
        vault=json.loads(raw);vault['kitchenDishes']=dishes
        subprocess.run(['adb','shell','run-as',PKG,'sh','-c',"'cat > files/inkord-v5-vault.json'"],
                       input=json.dumps(vault,ensure_ascii=False).encode(),check=True,timeout=20)
        adb('shell','am','start','-W','-n',PKG+'/.MainActivity')
        wait_for('工作室顶栏')
        return json.loads(adb('exec-out','run-as',PKG,'cat','files/inkord-v5-vault.json'))['kitchenDishes']
    custom={'id':'seed_dish_4','name':'红三剁','category':'家常菜','ingredients':'合成食材','notes':'合成自定义做法','favorite':True,'imageBase64':'c3ludGhldGlj','updatedAt':42}
    assert reset_vault([custom])==[custom], 'recipe changed on restart'
    assert reset_vault([])==[], 'intentional empty recipes were reseeded'
    print('native smoke and persisted recipe protection passed',flush=True)
try:
    run()
finally:
    logs=adb('logcat','-d','-v','brief')
    (P/'logcat.txt').write_text(logs,encoding='utf-8')
    assert 'FATAL EXCEPTION' not in logs or 'Process: '+PKG not in logs, 'App crash in logcat'
