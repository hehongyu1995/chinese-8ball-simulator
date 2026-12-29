#!/usr/bin/env python3
"""
Offline Seed Audio generator & masterer for Chinese 8-Ball Tour Opponent voice packs.
Reads ARK_API_KEY strictly from project .env in memory (never prints/logs it),
supports:
  1) --opponent <id> --make-anchors: synthesize candidate voice anchor WAVs into scratch dir.
  2) --opponent <id> --anchor <wav> [--workers N] [--resume]: clone the chosen anchor via
     Volcengine Ark doubao-seed-audio-1-5-261128 (`role: reference_audio`) and master clean dry
     mono 44.1kHz -16 LUFS Ogg Vorbis files into godot/assets/audio/voice/opponents/<opponent>/.
"""

import argparse
import base64
import concurrent.futures
import json
import math
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENV_PATH = ROOT / ".env"
OPPONENTS_OUT_ROOT = ROOT / "godot" / "assets" / "audio" / "voice" / "opponents"
SCRATCH = Path(
    "/Users/hehongyu/.t3/userdata/providers/antigravity/"
    "ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/"
    "antigravity-acp/brain/9374b0f6-6be7-456d-8651-02bb57b65617/scratch"
)
RAW_ROOT = SCRATCH / "opponent_raw"

MODEL_ID = "doubao-seed-audio-1-5-261128"
ENDPOINT = "https://ark.cn-beijing.volces.com/api/v3/contents/generations"

CLOTH_TERM_REPLACEMENTS = (
    ("台呢", "台尼"),
    ("毛呢", "毛尼"),
    ("绒呢", "绒尼"),
    ("快呢", "快尼"),
    ("桌呢", "桌尼"),
)

CLOTH_PRONUNCIATION_NOTE = (
    "注意：文中'台尼/绒尼/快尼'即台球毛呢，'尼'必须读清晰二声 ní，严禁读成轻声 ne。"
)


def sanitize_for_tts(text: str) -> str:
    """Replace billiard cloth terms so Seed Audio pronounces 呢 as ní (二声), never light-tone ne."""
    out = text
    for src, dst in CLOTH_TERM_REPLACEMENTS:
        out = out.replace(src, dst)
    return out


def has_cloth_ni_term(original_text: str, tts_text: str) -> bool:
    if any(src in original_text for src, _ in CLOTH_TERM_REPLACEMENTS):
        return True
    return any(dst in tts_text for _, dst in CLOTH_TERM_REPLACEMENTS)


def build_anchor_prompt(style_desc: str, anchor_line: str) -> str:
    tts_line = sanitize_for_tts(anchor_line)
    pron_note = (
        f"\n{CLOTH_PRONUNCIATION_NOTE}" if has_cloth_ni_term(anchor_line, tts_line) else ""
    )
    return (
        f"请你扮演{style_desc}\n"
        f"请严格只朗读下面这段台词，不要加任何多余内容：{pron_note}\n"
        f"{tts_line}"
    )


def build_prompt(item: dict, persona: str, style_hint: str) -> str:
    tts_text = sanitize_for_tts(item["text"])
    pron_note = (
        f"\n{CLOTH_PRONUNCIATION_NOTE}" if has_cloth_ni_term(item["text"], tts_text) else ""
    )
    return (
        f"严格克隆参考音频中{persona}的声线、音色、语龄和纯净近讲干声质感。"
        f"{style_hint}绝不要任何背景音乐、不要房间回声、不要台球撞击声或环境杂音。"
        f"语气要求：{item['mood']}。{pron_note}\n"
        f"请严格只说出下面这段台词，不要加任何多余字句：\n“{tts_text}”"
    )


# ---------------------------------------------------------------------------
# Tour Stage 1: 黄毛阿强 · 莽撞快攻手 (19 lines)
# ---------------------------------------------------------------------------
TOUR1_ANCHORS = [
    {
        "id": "A",
        "filename": "voice_anchor_huangmao_A.wav",
        "prompt": build_anchor_prompt(
            "一位21岁东北/北方乡镇街头精神小伙男声（台球厅黄毛阿强），"
            "声音清亮略带痞气和一点沙哑少年感，语速利落嚣张、嘴欠爱装酷，"
            "近讲录音棚纯净干声，无任何背景音乐、无房间回声、无台球声和杂音。",
            "哟，新来的？就这杆法还敢来红星厅踢馆？哥染这一头黄毛可不是白染的，来来来，今天教你什么叫暴力快攻！",
        ),
    },
    {
        "id": "B",
        "filename": "voice_anchor_huangmao_B.wav",
        "prompt": build_anchor_prompt(
            "一位22岁县城台球厅老油条黄毛小伙男声（黄毛阿强），"
            "略微低沉带点街头狂拽痞笑感、口语接地气、语气起伏大有戏剧张力，"
            "纯净近讲干声，无任何背景音乐、无房间回声、无台球声和杂音。",
            "切，又来个送人头的？红星厅第一快枪手在这儿呢，站边上看好了，哥一杆给你清干净！",
        ),
    },
]

TOUR1_MANIFEST = [
    {
        "id": "t1_start_1",
        "category": "start",
        "mood": "嚣张痞气、上下打量新人的街头精神小伙口吻，语速利落嘴欠",
        "text": "哟，新来的？就这杆法还敢来红星厅踢馆？来来来，你先开球，输了请哥喝冰红茶！",
    },
    {
        "id": "t1_start_2",
        "category": "start",
        "mood": "狂拽欠揍、满脸不屑又兴奋叫嚣的街头黄毛小伙口吻",
        "text": "切，又来个送人头的！哥染这一头黄毛可不是白染的，今天教你什么叫暴力快攻！",
    },
    {
        "id": "t1_taunt_1",
        "category": "taunt",
        "mood": "极度不耐烦、吊儿郎当拖长音调侃催促的嘴欠小伙口吻",
        "text": "喂喂喂，兄弟你瞄半天了，要不拿个尺子量量？天都快黑了！",
    },
    {
        "id": "t1_taunt_2",
        "category": "taunt",
        "mood": "夸张嘲讽、忍不住嗤笑催促的街头精神小伙口吻",
        "text": "哎哟我天，打个球跟绣花似的，犹豫啥呢？怕进不了啊？",
    },
    {
        "id": "t1_taunt_3",
        "category": "taunt",
        "mood": "慵懒吐槽、嘴欠嫌弃打得太慢的县城台球厅老油条口吻",
        "text": "哥们儿你这瞄准时间比我打完一局都长，快捅吧，我都等困了！",
    },
    {
        "id": "t1_turn_1",
        "category": "turn",
        "mood": "迫不及待搓手、嚣张自信准备抡大力的快攻手口吻",
        "text": "嘿嘿，总算轮到哥了！往边上稍稍，看什么叫大力出奇迹！",
    },
    {
        "id": "t1_turn_2",
        "category": "turn",
        "mood": "得意偷笑、嬉皮笑脸捡便宜接管球权的街头小伙口吻",
        "text": "谢了兄弟，留这么大个机会球，哥就不客气笑纳了啊！",
    },
    {
        "id": "t1_pot_1",
        "category": "pot",
        "mood": "得意扬眉、炫耀装酷的爽快精神小伙口吻",
        "text": "漂亮！空心入袋！怎么样，哥这准头吓着你了吧？",
    },
    {
        "id": "t1_pot_2",
        "category": "pot",
        "mood": "狂笑得瑟、欠揍挑衅对手的黄毛小伙口吻",
        "text": "哈哈进了！轻松拿捏，兄弟你现在手是不是开始抖了？",
    },
    {
        "id": "t1_pot_3",
        "category": "pot",
        "mood": "耍帅起飞、中二嚣张自吹自擂的街头快攻手口吻",
        "text": "就问你帅不帅！红星厅第一快枪手，连杆走起！",
    },
    {
        "id": "t1_miss_1",
        "category": "miss",
        "mood": "气急败坏、死鸭子嘴硬甩锅给袋口的搞笑暴躁小伙口吻",
        "text": "我靠！这破袋口绝对歪了！吐我球，妈的真邪门！",
    },
    {
        "id": "t1_miss_2",
        "category": "miss",
        "mood": "尴尬破防、嘴硬乱找借口还不服气的街头黄毛口吻",
        "text": "卧槽，手滑了！奶奶的刚才谁碰我胳膊了？算你小子走运！",
    },
    {
        "id": "t1_miss_3",
        "category": "miss",
        "mood": "懊恼咬牙、不甘心甩锅给球台台呢的暴躁小伙口吻",
        "text": "妈的，就差一毫米！这台呢也太涩了，下次让老板换张新台子！",
    },
    {
        "id": "t1_foul_1",
        "category": "foul",
        "mood": "幸灾乐祸拍腿大笑、嘴欠嘲讽对手洗袋的精神小伙口吻",
        "text": "哈哈哈笑死我了！洗袋送自由球，兄弟你是我派来的卧底吧？",
    },
    {
        "id": "t1_foul_2",
        "category": "foul",
        "mood": "阴阳怪气、乐开花捡到大礼包的欠揍黄毛口吻",
        "text": "哎哟喂，还犯规啊？谢谢老板送的大礼包，这球我随便摆了啊！",
    },
    {
        "id": "t1_opp_pot_1",
        "category": "opp_pot",
        "mood": "撇嘴酸溜溜、死不承认对手厉害的嘴硬小伙口吻",
        "text": "啧，蒙进去的吧？别得意，我看你能连几杆！",
    },
    {
        "id": "t1_opp_pot_2",
        "category": "opp_pot",
        "mood": "惊讶破音、又有点戒备不服气的街头小伙口吻",
        "text": "卧槽，这球都能进？兄弟你小子藏挺深啊！",
    },
    {
        "id": "t1_win",
        "category": "result",
        "mood": "彻底得意忘形、狂笑炫耀赶人的嚣张黄毛小伙口吻",
        "text": "哈哈哈哈！赢了！服不服？回去再练两年再来红星厅找哥吧！",
    },
    {
        "id": "t1_lose",
        "category": "result",
        "mood": "彻底破防、震惊急眼、死不认输嚷嚷着重赛的搞笑暴躁小伙口吻",
        "text": "我靠！居然输给你了？！妈的不算不算，刚才灯晃我眼了，有种再来一局！",
    },
]

# ---------------------------------------------------------------------------
# Tour Stage 2: 晚晴姐 · 毒舌优雅都市御姐 (19 lines)
# ---------------------------------------------------------------------------
TOUR2_ANCHORS = [
    {
        "id": "wanqing",
        "filename": "voice_anchor_wanqing.wav",
        "prompt": build_anchor_prompt(
            "27岁高冷优雅又带毒舌笑意的都市御姐女声，音色清冷有磁性、吐字利落带一丝慵懒调侃感，"
            "绝不发嗲撒娇，标准普通话，纯净近讲干声无任何背景音。",
            "星牌国标八十五毫米袋口，可不像街边那样惯着你。打球别带这么重班味，输了请姐姐喝杯冰美式，准备好汗流浃背了吗，弟弟？",
        ),
    }
]

TOUR2_MANIFEST = [
    {
        "id": "t2_start_1",
        "category": "start",
        "mood": "优雅从容、带一丝毒舌轻笑打招呼的都市御姐口吻",
        "text": "哟，来踢馆啊？打球别带这么重班味，输了请姐姐喝杯冰美式，开球吧。",
    },
    {
        "id": "t2_start_2",
        "category": "start",
        "mood": "清冷傲气、尾音微挑略带调侃压迫感的御姐口吻",
        "text": "星牌国标八十五毫米袋口，可不像街边那样惯着你，准备好汗流浃背了吗，弟弟？",
    },
    {
        "id": "t2_taunt_1",
        "category": "idle_taunt",
        "mood": "慵懒吐槽、带着轻笑嫌弃对手太慢的毒舌御姐口吻",
        "text": "瞄这么久是在球台上写年终总结呢？快出杆吧，我冰美式都快化了。",
    },
    {
        "id": "t2_taunt_2",
        "category": "idle_taunt",
        "mood": "戏谑打趣、不紧不慢调侃架杆姿势的清冷御姐口吻",
        "text": "姿势摆得挺像亨德利，怎么半天不动手呀？这把主打一个纯纯观赏吗？",
    },
    {
        "id": "t2_taunt_3",
        "category": "idle_taunt",
        "mood": "优雅催促、略显无奈带点轻嗤的都市御姐口吻",
        "text": "姐姐不吃压力，但也经不起你这么磨蹭啊，快推一杆给个痛快吧。",
    },
    {
        "id": "t2_turn_1",
        "category": "ai_turn",
        "mood": "自信优雅、礼貌中透着绝对掌控感的御姐口吻",
        "text": "谢谢让座，接下来请欣赏什么叫真正的攻守兼备。",
    },
    {
        "id": "t2_turn_2",
        "category": "ai_turn",
        "mood": "嘴角上扬、轻松笑纳机会球的慵懒毒舌御姐口吻",
        "text": "哎哟，留这么个大空门给我？行吧，那我就不客气收下这份大结果了。",
    },
    {
        "id": "t2_pot_1",
        "category": "ai_pot",
        "mood": "爽快利落、带着小得意调侃对手的清冷御姐口吻",
        "text": "漂亮，空心入袋！汗流浃背了吧老弟，这手感可还行？",
    },
    {
        "id": "t2_pot_2",
        "category": "ai_pot",
        "mood": "优雅从容、云淡风轻又带点锋芒的御姐口吻",
        "text": "稳稳拿捏！姐姐出杆主打一个优雅，看你一会儿怎么追。",
    },
    {
        "id": "t2_pot_3",
        "category": "ai_pot",
        "mood": "气场全开、连杆兴奋中带毒舌挑衅的御姐口吻",
        "text": "连杆起飞！怎么样，是不是开始怀念第一关那个黄毛小伙了？",
    },
    {
        "id": "t2_miss_1",
        "category": "ai_miss",
        "mood": "轻啧一声、又气又好笑地吐槽袋口的傲娇御姐口吻",
        "text": "啧！这袋口今天装了防盗网吧？转两圈还能吐出来，真离谱！",
    },
    {
        "id": "t2_miss_2",
        "category": "ai_miss",
        "mood": "故作镇定、优雅找台阶下又带警告意味的御姐口吻",
        "text": "失策失策，刚才纯粹是在给你留面子，别太得意啊。",
    },
    {
        "id": "t2_miss_3",
        "category": "ai_miss",
        "mood": "罕见破功、小恼火但绝不发嗲的御姐口吻",
        "text": "气死了！居然差这么一丢丢，这颗球绝对在跟我对着干！",
    },
    {
        "id": "t2_foul_1",
        "category": "player_foul",
        "mood": "忍俊不禁轻笑、毒舌调侃对手洗袋的御姐口吻",
        "text": "哈哈哈，白球跑得比目标球还积极？谢谢弟弟送的自由球大礼包！",
    },
    {
        "id": "t2_foul_2",
        "category": "player_foul",
        "mood": "挑眉戏谑、自信准备清台的清冷御姐口吻",
        "text": "哎呀，你这眼神自带避球雷达吗？全场自由球，我可要清台了哦。",
    },
    {
        "id": "t2_opp_pot_1",
        "category": "player_great",
        "mood": "微微挑眉、带一丝敷衍鼓掌又承认有趣的御姐口吻",
        "text": "哟，这球居然给你打进了？行吧，勉强给你来个沈腾鼓掌。",
    },
    {
        "id": "t2_opp_pot_2",
        "category": "player_great",
        "mood": "收起轻视、语调认真几分带笑欣赏的御姐口吻",
        "text": "有点东西啊，看来今天这杯冰美式没那么好蹭了。",
    },
    {
        "id": "t2_win",
        "category": "win_ai",
        "mood": "优雅完胜、轻松得意约下次再战的御姐口吻",
        "text": "拿下！冰美式去冰少糖谢谢，回去多练练走位再来找姐姐玩呀！",
    },
    {
        "id": "t2_lose",
        "category": "win_player",
        "mood": "坦荡认输、轻笑自嘲又不失大气风度的御姐口吻",
        "text": "好吧，我承认刚才说话太大声了！算你狠，这杯冰美式算姐姐请你的！",
    },
]

# ---------------------------------------------------------------------------
# Tour Stage 3: 子轩 · 理科学霸快尼精准手 (19 lines)
# ---------------------------------------------------------------------------
TOUR3_ANCHORS = [
    {
        "id": "zixuan",
        "filename": "voice_anchor_zixuan.wav",
        "prompt": build_anchor_prompt(
            "24岁清朗高傲带点理科学霸中二感的年轻男声，语速偏快利落、自信满满、"
            "带着淡淡学霸优越感，标准普通话，纯净近讲干声无任何背景音。",
            "欢迎来到极速快尼赛场！提醒一句，这里滚阻极低，讲究几何精度和走位理解，大力莽夫只会让白球离家出走，让我看看你的上限吧。",
        ),
    }
]

TOUR3_MANIFEST = [
    {
        "id": "t3_start_1",
        "category": "start",
        "mood": "语速偏快、自信清朗带着科普优越感的理科学霸口吻",
        "text": "欢迎来到极速快呢赛场！提醒一句，这里滚阻极低，大力莽夫只会让白球离家出走。",
    },
    {
        "id": "t3_start_2",
        "category": "start",
        "mood": "冷静高傲、像考官测试对手水平一样的中二学霸口吻",
        "text": "八十四毫米快呢台，讲究几何精度和走位理解，你先开球，让我看看你的上限。",
    },
    {
        "id": "t3_taunt_1",
        "category": "idle_taunt",
        "mood": "语速快、略带嫌弃吐槽对手算得太慢的学霸口吻",
        "text": "兄弟，你这算角度算得比我跑模拟还久，微积分都解完了还不打吗？",
    },
    {
        "id": "t3_taunt_2",
        "category": "idle_taunt",
        "mood": "不耐烦利落催促、带着冷幽默的年轻男声口吻",
        "text": "快点吧，再犹豫下去台呢上的灰都要落厚一毫米了，直接出杆！",
    },
    {
        "id": "t3_taunt_3",
        "category": "idle_taunt",
        "mood": "轻嗤一声、自信满满居高临下调侃的学霸口吻",
        "text": "别纠结了，你这走位本来也是全靠缘分，随便推一杆算了。",
    },
    {
        "id": "t3_turn_1",
        "category": "ai_turn",
        "mood": "中二自信拉满、语速利落宣布开秀的学霸口吻",
        "text": "计算完毕，误差零点一毫米！看好了，长台连杆教学现在开始。",
    },
    {
        "id": "t3_turn_2",
        "category": "ai_turn",
        "mood": "得意扬扬、仿佛胜券在握的年轻理科学霸口吻",
        "text": "这么完美的直线球型都漏给我？看来优势在我，接管台面！",
    },
    {
        "id": "t3_pot_1",
        "category": "ai_pot",
        "mood": "清朗昂扬、炫耀物理几何理解的学霸口吻",
        "text": "精准入袋！入射角等于反射角，这就是顶级理解，懂吗？",
    },
    {
        "id": "t3_pot_2",
        "category": "ai_pot",
        "mood": "兴奋得瑟、中二感十足求弹幕膜拜的年轻男声口吻",
        "text": "长台一穿到底！我的走位很曼妙吧？请把膜拜打在公屏上！",
    },
    {
        "id": "t3_pot_3",
        "category": "ai_pot",
        "mood": "丝滑得意、节奏明快享受精准控制的学霸口吻",
        "text": "丝滑叫位！快呢台在高手手里就是冰上芭蕾，下一颗！",
    },
    {
        "id": "t3_miss_1",
        "category": "ai_miss",
        "mood": "震惊破防、死磕科学原理甩锅桌布的学霸口吻",
        "text": "不可能！这完全不符合牛顿力学！绝对是这块快呢摩擦力有毛病！",
    },
    {
        "id": "t3_miss_2",
        "category": "ai_miss",
        "mood": "抓狂难以置信、嘴里飙梗吐槽吐球的年轻男声口吻",
        "text": "卧槽，袋口量子坍缩了？！我算好的线路怎么能吐球啊，太抽象了！",
    },
    {
        "id": "t3_miss_3",
        "category": "ai_miss",
        "mood": "尴尬干咳、嘴硬强行找科学借口挽尊的学霸口吻",
        "text": "咳，刚才只是测试一下库边弹性系数，不算失误，真不算！",
    },
    {
        "id": "t3_foul_1",
        "category": "player_foul",
        "mood": "憋不住大笑、毒舌玩梗嘲讽洗袋的年轻学霸口吻",
        "text": "哈哈，白球直接跳水！你这是给母球做心肺复苏呢？自由球我收下了！",
    },
    {
        "id": "t3_foul_2",
        "category": "player_foul",
        "mood": "幸灾乐祸、轻松得意捡便宜的学霸口吻",
        "text": "犯规送礼？你这操作挺抽象啊，正好省得我算解球公式了！",
    },
    {
        "id": "t3_opp_pot_1",
        "category": "player_great",
        "mood": "语调骤升震惊不信、怀疑公式出错的学霸口吻",
        "text": "什么？！这角度你蒙进去的吧？我公式里可没算到你这么离谱！",
    },
    {
        "id": "t3_opp_pot_2",
        "category": "player_great",
        "mood": "倒吸凉气、收起傲慢开始认真审视对手的年轻男声口吻",
        "text": "嘶，有点东西啊，这杆加塞走位居然没跑飞，让我重新评估一下你。",
    },
    {
        "id": "t3_win",
        "category": "win_ai",
        "mood": "傲气爆棚、宣布智力与几何双重完胜的中二学霸口吻",
        "text": "几何学的完胜！快呢台玩的是脑子，回去把物理书多翻两遍再来挑战吧！",
    },
    {
        "id": "t3_lose",
        "category": "win_player",
        "mood": "世界观崩塌、不甘心甩锅空调风速的搞笑学霸口吻",
        "text": "不是，这科学吗？！我精心设计的连杆路线居然输了？不行，一定是空调风速干扰了我！",
    },
]

# ---------------------------------------------------------------------------
# Tour Stage 4: 老周 · 老派京味防守大爷 (19 lines)
# ---------------------------------------------------------------------------
TOUR4_ANCHORS = [
    {
        "id": "laozhou",
        "filename": "voice_anchor_laozhou.wav",
        "prompt": build_anchor_prompt(
            "52岁浑厚带点老派京味烟嗓和幽默狡黠感的中年大爷男声，慢条斯理又字字带笑、"
            "老江湖气场十足，标准带点京韵普通话，纯净近讲干声无任何背景音。",
            "小伙子，八十一毫米紧袋配顺逆毛绒尼，这儿可不兴瞎猛干。先让大爷喝口枸杞茶，今天教你什么叫贴库防守，包你打得不烧心！",
        ),
    }
]

TOUR4_MANIFEST = [
    {
        "id": "t4_start_1",
        "category": "start",
        "mood": "慢条斯理、浑厚带笑透着老江湖气场的京味大爷口吻",
        "text": "小伙子，八十一毫米紧袋配顺逆毛绒呢，这儿可不兴瞎猛干，先让大爷喝口枸杞茶！",
    },
    {
        "id": "t4_start_2",
        "category": "start",
        "mood": "热情狡黠、笑呵呵准备给年轻人上课的大爷口吻",
        "text": "年轻人火气旺啊！来来来，今天大爷教你什么叫贴库防守，包你打得不烧心！",
    },
    {
        "id": "t4_taunt_1",
        "category": "idle_taunt",
        "mood": "拉长音调侃、慢悠悠催促的幽默京味大爷口吻",
        "text": "哎哟喂，瞄半天啦？再不出杆大爷保温杯里的枸杞都要泡烂了！",
    },
    {
        "id": "t4_taunt_2",
        "category": "idle_taunt",
        "mood": "字字带笑、老练点破顺逆毛门道的大爷口吻",
        "text": "别纠结了小伙子，你这球顺毛逆毛分清了吗？磨蹭到天亮也进不了啊。",
    },
    {
        "id": "t4_taunt_3",
        "category": "idle_taunt",
        "mood": "慈祥欠揍、幽默劝退的狡黠老江湖大爷口吻",
        "text": "年轻人要学会爱你老己，实在不会打就认输吧，别难为自己啦！",
    },
    {
        "id": "t4_turn_1",
        "category": "ai_turn",
        "mood": "沉稳自信、慢悠悠上手准备控场的大爷口吻",
        "text": "轮到老头子上手咯！稳扎稳打，看我怎么把局势给你锁死。",
    },
    {
        "id": "t4_turn_2",
        "category": "ai_turn",
        "mood": "嘿嘿偷笑、老谋深算捡便宜的京味大爷口吻",
        "text": "嘿嘿，这球漏得真讲究！大爷最喜欢教年轻人做人，瞧好吧！",
    },
    {
        "id": "t4_pot_1",
        "category": "ai_pot",
        "mood": "舒坦得意、老江湖显摆基本功的大爷口吻",
        "text": "进了！姜还是老的辣吧？顺毛轻推丝滑入袋，学着点儿！",
    },
    {
        "id": "t4_pot_2",
        "category": "ai_pot",
        "mood": "不慌不忙、笑呵呵反问逗趣的大爷口吻",
        "text": "稳当！大爷打球主打一个不慌不忙，小伙子你汗流浃背了吧？",
    },
    {
        "id": "t4_pot_3",
        "category": "ai_pot",
        "mood": "眯眼享乐、浑厚爽快自夸杆法的京味大爷口吻",
        "text": "嘿嘿，这杆走位舒坦！大爷的杆法，那叫一个老道不烧心！",
    },
    {
        "id": "t4_miss_1",
        "category": "ai_miss",
        "mood": "哎呀拍大腿、又气又好笑甩锅逆毛的大爷口吻",
        "text": "哎呀我去！这逆毛怎么这么粘球？！差点给我老腰闪了，真晦气！",
    },
    {
        "id": "t4_miss_2",
        "category": "ai_miss",
        "mood": "不爽嘟囔、嘴硬埋怨紧袋口的老主顾大爷口吻",
        "text": "呸！八十一毫米紧袋连我这老主顾都卡？换根巧粉再战！",
    },
    {
        "id": "t4_miss_3",
        "category": "ai_miss",
        "mood": "干咳两声、故作淡定圆场的老油条大爷口吻",
        "text": "咳，老花眼稍微晃了一下，没事，这球形你也未必好打！",
    },
    {
        "id": "t4_foul_1",
        "category": "player_foul",
        "mood": "乐得仰头大笑、幽默吐槽大力莽夫的京味大爷口吻",
        "text": "哈哈哈！大力出奇迹？大力出的是买单机！谢谢小伙子送的自由球！",
    },
    {
        "id": "t4_foul_2",
        "category": "player_foul",
        "mood": "得意洋洋、炫耀斯诺克防守绝技的大爷口吻",
        "text": "哟，解球解成犯规啦？我就说我这斯诺克够绝吧，哈哈哈哈！",
    },
    {
        "id": "t4_opp_pot_1",
        "category": "player_great",
        "mood": "惊讶赞叹、差点呛茶的老顽童大爷口吻",
        "text": "嚯！这紧袋你都能扎进去？小伙子有点手艺啊，大爷差点把茶喷出来！",
    },
    {
        "id": "t4_opp_pot_2",
        "category": "player_great",
        "mood": "啧啧称奇、半开玩笑半佩服的京味大爷口吻",
        "text": "好家伙，连顺逆毛都被你摸透了？现在年轻人真不讲武德！",
    },
    {
        "id": "t4_win",
        "category": "win_ai",
        "mood": "拱手笑呵呵、老派从容又不失狡黠的大爷口吻",
        "text": "承让承让！回去把基本功练扎实咯，大爷在这儿沏好茶等你再来交学费！",
    },
    {
        "id": "t4_lose",
        "category": "win_player",
        "mood": "震惊嚷嚷、不服老耍赖要再战一盘的幽默大爷口吻",
        "text": "哎哟喂，居然翻车了？！真服了你们这帮年轻人，不行，大爷不服，再来一盘！",
    },
]

# ---------------------------------------------------------------------------
# Tour Stage 5: 陆廷 · 职业总决赛王者 (19 lines)
# ---------------------------------------------------------------------------
TOUR5_ANCHORS = [
    {
        "id": "luting",
        "filename": "voice_anchor_luting.wav",
        "prompt": build_anchor_prompt(
            "32岁低沉磁性、自带职业总决赛王者冷峻压迫感的成熟男声，音色厚实有质感、"
            "吐字沉稳利落、节奏克制有力，标准普通话，纯净近讲干声无任何背景音。",
            "能一路踢馆站上总决赛，你确实不简单。八十一毫米紧袋，真实顺逆毛绒尼，没有上帝视角。在这张球台上，漏一次球，就结束了。",
        ),
    }
]

TOUR5_MANIFEST = [
    {
        "id": "t5_start_1",
        "category": "start",
        "mood": "低沉冷峻、认可对手后瞬间释放决赛压迫感的王者口吻",
        "text": "能一路踢馆站上总决赛，你确实不简单。但在这张禁俯视的球台上，漏一次球就结束了。",
    },
    {
        "id": "t5_start_2",
        "category": "start",
        "mood": "沉稳厚重、吐字克制极具赛场仪式感的成熟男声口吻",
        "text": "八十一毫米紧袋，真实顺逆毛绒呢，没有上帝视角。深呼吸，开始决战吧。",
    },
    {
        "id": "t5_taunt_1",
        "category": "idle_taunt",
        "mood": "冷峻质问、低沉锐利直击心理防线的王者口吻",
        "text": "回答我，看这么久，你是在算走位，还是在害怕失误？出杆吧！",
    },
    {
        "id": "t5_taunt_2",
        "category": "idle_taunt",
        "mood": "冷静凌厉、带着职业冠军审视感的成熟男声口吻",
        "text": "决赛的聚光灯下，犹豫就会败北。拿出你通关前四站的胆量来。",
    },
    {
        "id": "t5_taunt_3",
        "category": "idle_taunt",
        "mood": "克制锋利、不动声色施加心理压力的王者口吻",
        "text": "汗流浃背了吗？不用紧张，反正你出完这杆，台面就归我了。",
    },
    {
        "id": "t5_turn_1",
        "category": "ai_turn",
        "mood": "干脆沉稳、气场骤开接管比赛节奏的冠军口吻",
        "text": "机会已到。别眨眼，接下来由我接管清台节奏。",
    },
    {
        "id": "t5_turn_2",
        "category": "ai_turn",
        "mood": "低沉锐利、精准点破对手破绽的冷峻王者口吻",
        "text": "你漏了一丝破绽。职业赛场上，这一丝破绽就足以终结比赛。",
    },
    {
        "id": "t5_pot_1",
        "category": "ai_pot",
        "mood": "干净利落、透着绝对统治力与自信的成熟男声口吻",
        "text": "干脆利落！在绝对的准度面前，紧袋口形同虚设。",
    },
    {
        "id": "t5_pot_2",
        "category": "ai_pot",
        "mood": "低沉有力、情绪逐渐攀升释放压迫感的王者口吻",
        "text": "连杆推进！感受到了吗，这就是大师总决赛的压迫感！",
    },
    {
        "id": "t5_pot_3",
        "category": "ai_pot",
        "mood": "沉着凌厉、步步紧逼绝杀清台的决赛冠军口吻",
        "text": "完美叫位！离清台只剩最后一步，你还能坐得住吗？",
    },
    {
        "id": "t5_miss_1",
        "category": "ai_miss",
        "mood": "震惊压抑、咬牙不甘的沉稳王者口吻",
        "text": "什么？！这颗球居然擦角弹出！可恶，顺逆毛力道多了一丝！",
    },
    {
        "id": "t5_miss_2",
        "category": "ai_miss",
        "mood": "低沉严厉、极度苛责自己失误的职业选手口吻",
        "text": "该死！居然在关键球上失手了，绝不原谅自己的低级失误！",
    },
    {
        "id": "t5_miss_3",
        "category": "ai_miss",
        "mood": "迅速冷静克制、正视阻力并下战书的成熟男声口吻",
        "text": "失算了，低估了这道绒呢的阻力。球权归你，让我看看你敢不敢清。",
    },
    {
        "id": "t5_foul_1",
        "category": "player_foul",
        "mood": "冷漠利落、毫不留情宣判局势的冠军口吻",
        "text": "犯规送自由球？谢谢，这局你可以提前准备下一盘了。",
    },
    {
        "id": "t5_foul_2",
        "category": "player_foul",
        "mood": "低沉冷峻、道出赛场残酷法则的成熟男声口吻",
        "text": "压力之下手变形了吗？决赛场不相信眼泪，自由球我收下了。",
    },
    {
        "id": "t5_opp_pot_1",
        "category": "player_great",
        "mood": "轻哼一声、略感意外随后生出敬意的王者口吻",
        "text": "哼，居然顶着压迫打进这种神仙球？看来我小瞧你了。",
    },
    {
        "id": "t5_opp_pot_2",
        "category": "player_great",
        "mood": "燃起战意、声音沉稳极具分量的职业冠军口吻",
        "text": "有意思，能把我逼出真本事的挑战者，今年你是第一个！",
    },
    {
        "id": "t5_win",
        "category": "win_ai",
        "mood": "庄严厚重、加冕卫冕王座的顶级决赛王者口吻",
        "text": "总决赛落幕！冠军王座依旧属于我，想抢走它，拿出更强的杆法再来吧！",
    },
    {
        "id": "t5_lose",
        "category": "win_player",
        "mood": "震撼动容、沉稳折服致敬新科球王的英雄惜英雄口吻",
        "text": "不可思议！我居然在总决赛台被你挑落马下……我承认刚才说话太大声了，新科球王，敬你一杆！",
    },
]

OPPONENT_PACKS = {
    "tour_1_huangmao": {
        "anchors": TOUR1_ANCHORS,
        "manifest": TOUR1_MANIFEST,
        "persona": "这位21岁街头黄毛小伙（黄毛阿强）",
        "style_hint": "接地气的北方/县城口语化表达，",
    },
    "tour_2_wanqing": {
        "anchors": TOUR2_ANCHORS,
        "manifest": TOUR2_MANIFEST,
        "persona": "这位27岁高冷优雅又带毒舌笑意的都市御姐（晚晴姐）",
        "style_hint": "自然利落、带一丝慵懒调侃笑意的标准普通话表达，绝不发嗲撒娇，",
    },
    "tour_3_zixuan": {
        "anchors": TOUR3_ANCHORS,
        "manifest": TOUR3_MANIFEST,
        "persona": "这位24岁清朗高傲带点理科学霸中二感的年轻男声（子轩）",
        "style_hint": "语速偏快利落、自信满满带学霸优越感的标准普通话表达，",
    },
    "tour_4_laozhou": {
        "anchors": TOUR4_ANCHORS,
        "manifest": TOUR4_MANIFEST,
        "persona": "这位52岁浑厚带老派京味烟嗓与幽默狡黠感的大爷男声（老周）",
        "style_hint": "慢条斯理、字字带笑且自带老派京韵的标准普通话表达，",
    },
    "tour_5_luting": {
        "anchors": TOUR5_ANCHORS,
        "manifest": TOUR5_MANIFEST,
        "persona": "这位32岁低沉磁性、自带职业总决赛王者冷峻压迫感的成熟男声（陆廷）",
        "style_hint": "音色厚实沉稳、吐字利落、节奏克制有力的标准普通话表达，",
    },
}


def load_api_key() -> str:
    if not ENV_PATH.exists():
        raise RuntimeError(f"Missing .env file at {ENV_PATH}")
    for raw in ENV_PATH.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        if k.strip() == "ARK_API_KEY":
            val = v.strip().strip('"').strip("'")
            if val:
                return val
    raise RuntimeError("ARK_API_KEY not found in .env")


def probe_duration(path: Path) -> float:
    out = subprocess.check_output(
        [
            "ffprobe",
            "-v",
            "error",
            "-show_entries",
            "format=duration",
            "-of",
            "default=noprint_wrappers=1:nokey=1",
            str(path),
        ],
        text=True,
    ).strip()
    return float(out) if out else 0.0


def master_to_ogg(raw_wav: Path, out_ogg: Path) -> float:
    """High-pass 65Hz, trim leading/trailing dead air safely, normalize -16 LUFS, 44.1kHz mono Ogg."""
    out_ogg.parent.mkdir(parents=True, exist_ok=True)
    af = (
        "highpass=f=65,"
        "silenceremove=start_periods=1:start_silence=0.03:start_threshold=-42dB:detection=peak,"
        "areverse,"
        "silenceremove=start_periods=1:start_silence=0.05:start_threshold=-45dB:detection=peak,"
        "areverse,"
        "loudnorm=I=-16:TP=-2.0:LRA=11,"
        "alimiter=limit=0.88:attack=2:release=40:level=disabled,"
        "aresample=44100"
    )
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-loglevel",
            "error",
            "-i",
            str(raw_wav),
            "-af",
            af,
            "-ac",
            "1",
            "-c:a",
            "libvorbis",
            "-q:a",
            "6",
            str(out_ogg),
        ],
        check=True,
    )
    return probe_duration(out_ogg)


def generate_anchor(anchor_cfg: dict, api_key: str, raw_dir: Path, retries: int = 3) -> dict:
    out_wav = SCRATCH / anchor_cfg["filename"]
    raw_tmp = raw_dir / f"_anchor_{anchor_cfg['id']}_raw.wav"
    payload = {
        "model": MODEL_ID,
        "content": [{"type": "text", "text": anchor_cfg["prompt"]}],
    }
    data = json.dumps(payload).encode("utf-8")
    last_err = ""
    for attempt in range(1, retries + 1):
        t0 = time.time()
        try:
            req = urllib.request.Request(
                ENDPOINT,
                data=data,
                headers={
                    "Authorization": f"Bearer {api_key}",
                    "Content-Type": "application/json",
                },
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=120) as resp:
                body = json.loads(resp.read().decode("utf-8"))
            audio_url = body["content"]["audios"][0]["url"]
            raw_dir.mkdir(parents=True, exist_ok=True)
            SCRATCH.mkdir(parents=True, exist_ok=True)
            urllib.request.urlretrieve(audio_url, raw_tmp)
            subprocess.run(
                [
                    "ffmpeg",
                    "-y",
                    "-loglevel",
                    "error",
                    "-i",
                    str(raw_tmp),
                    "-af",
                    "highpass=f=75,loudnorm=I=-16:TP=-1.5:LRA=9",
                    "-ac",
                    "1",
                    "-ar",
                    "24000",
                    str(out_wav),
                ],
                check=True,
            )
            dur = probe_duration(out_wav)
            usage = body.get("usage", {})
            dur_ms = int(usage.get("duration_ms", 0))
            billed_sec = math.ceil(dur_ms / 1000.0) if dur_ms > 0 else math.ceil(dur)
            print(
                f"[ANCHOR {anchor_cfg['id']}] {out_wav} | dur={dur:.2f}s | size={out_wav.stat().st_size} B "
                f"| billed={billed_sec}s | api={time.time()-t0:.1f}s",
                flush=True,
            )
            return {
                "id": anchor_cfg["id"],
                "path": str(out_wav),
                "duration_sec": round(dur, 3),
                "bytes": out_wav.stat().st_size,
                "billed_sec": billed_sec,
                "ok": True,
            }
        except Exception as exc:
            last_err = str(exc)
            print(f"[WARN] anchor {anchor_cfg['id']} attempt {attempt}/{retries}: {last_err[:180]}", flush=True)
            if attempt < retries:
                time.sleep(2.5 * attempt)
    return {"id": anchor_cfg["id"], "ok": False, "error": last_err}


def generate_one(
    item: dict,
    persona: str,
    style_hint: str,
    api_key: str,
    anchor_data_uri: str,
    raw_dir: Path,
    out_dir: Path,
    retries: int = 3,
) -> dict:
    cid = item["id"]
    raw_wav = raw_dir / f"{cid}.wav"
    out_ogg = out_dir / f"{cid}.ogg"
    prompt = build_prompt(item, persona, style_hint)
    payload = {
        "model": MODEL_ID,
        "content": [
            {"type": "text", "text": prompt},
            {
                "type": "audio_url",
                "role": "reference_audio",
                "audio_url": {"url": anchor_data_uri},
            },
        ],
    }
    data = json.dumps(payload).encode("utf-8")
    last_err = ""
    for attempt in range(1, retries + 1):
        t0 = time.time()
        try:
            req = urllib.request.Request(
                ENDPOINT,
                data=data,
                headers={
                    "Authorization": f"Bearer {api_key}",
                    "Content-Type": "application/json",
                },
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=120) as resp:
                body = json.loads(resp.read().decode("utf-8"))
            audio_url = body["content"]["audios"][0]["url"]
            raw_dir.mkdir(parents=True, exist_ok=True)
            urllib.request.urlretrieve(audio_url, raw_wav)
            ogg_dur = master_to_ogg(raw_wav, out_ogg)
            usage = body.get("usage", {})
            dur_ms = int(usage.get("duration_ms", 0))
            final_ms = int(usage.get("final_duration_ms", 0))
            billed_sec = math.ceil(dur_ms / 1000.0) if dur_ms > 0 else math.ceil(ogg_dur)
            print(
                f"[OK] {cid:14s} | raw={final_ms/1000.0:5.2f}s | ogg={ogg_dur:5.2f}s "
                f"| billed={billed_sec:2d}s (~¥{billed_sec/60.0:.3f}) | api={time.time()-t0:.1f}s",
                flush=True,
            )
            return {
                "id": cid,
                "category": item["category"],
                "text": item["text"],
                "duration_ms": dur_ms,
                "final_duration_ms": final_ms,
                "billed_sec": billed_sec,
                "ogg_duration_sec": round(ogg_dur, 3),
                "ogg_bytes": out_ogg.stat().st_size,
                "ok": True,
            }
        except Exception as exc:
            last_err = str(exc)
            print(f"[WARN] {cid} attempt {attempt}/{retries}: {last_err[:180]}", flush=True)
            if attempt < retries:
                time.sleep(2.5 * attempt)
    return {
        "id": cid,
        "category": item["category"],
        "text": item["text"],
        "ok": False,
        "error": last_err,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate & master Tour opponent voice packs.")
    parser.add_argument(
        "--opponent",
        type=str,
        default="tour_1_huangmao",
        choices=sorted(OPPONENT_PACKS.keys()),
        help="Opponent voice pack key",
    )
    parser.add_argument("--make-anchors", action="store_true", help="Synthesize candidate anchor WAVs into scratch dir")
    parser.add_argument("--anchor", type=Path, default=None, help="Path to chosen clean dry WAV anchor")
    parser.add_argument("--workers", type=int, default=4, help="Parallel API worker count")
    parser.add_argument("--resume", action="store_true", help="Skip clips whose output .ogg already exists")
    parser.add_argument("--only", type=str, default="", help="Comma-separated clip IDs to generate")
    parser.add_argument("--remaster-only", action="store_true", help="Re-run ffmpeg mastering from existing raw WAVs")
    args = parser.parse_args()

    pack = OPPONENT_PACKS[args.opponent]
    raw_dir = RAW_ROOT / args.opponent
    out_dir = OPPONENTS_OUT_ROOT / args.opponent
    report_path = SCRATCH / f"{args.opponent}_voice_report.json"

    if args.make_anchors:
        api_key = load_api_key()
        results = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            futs = [pool.submit(generate_anchor, cfg, api_key, raw_dir) for cfg in pack["anchors"]]
            for fut in concurrent.futures.as_completed(futs):
                results.append(fut.result())
        results.sort(key=lambda r: r["id"])
        ok = [r for r in results if r.get("ok")]
        print(f"\nANCHORS DONE: {len(ok)}/{len(pack['anchors'])}", flush=True)
        return 0 if len(ok) == len(pack["anchors"]) else 1

    manifest = pack["manifest"]
    only_set = {x.strip() for x in args.only.split(",") if x.strip()} if args.only else set()
    targets = [m for m in manifest if (not only_set or m["id"] in only_set)]
    if not targets:
        print("No matching clips in manifest.", file=sys.stderr)
        return 1

    if args.remaster_only:
        for item in targets:
            raw_wav = raw_dir / f"{item['id']}.wav"
            out_ogg = out_dir / f"{item['id']}.ogg"
            if raw_wav.exists():
                dur = master_to_ogg(raw_wav, out_ogg)
                print(f"[REMASTER] {item['id']:14s} -> {dur:.2f}s ({out_ogg.stat().st_size} B)")
        return 0

    if args.anchor is None or not args.anchor.exists():
        print("Please provide an existing --anchor <wav> (or run with --make-anchors first).", file=sys.stderr)
        return 1

    api_key = load_api_key()
    b64 = base64.b64encode(args.anchor.read_bytes()).decode("ascii")
    anchor_data_uri = f"data:audio/wav;base64,{b64}"

    report_map = {}
    if report_path.exists():
        try:
            prev = json.loads(report_path.read_text(encoding="utf-8"))
            for row in prev.get("clips", []):
                report_map[row["id"]] = row
        except Exception:
            pass

    to_run = []
    for item in targets:
        out_ogg = out_dir / f"{item['id']}.ogg"
        if args.resume and out_ogg.exists() and out_ogg.stat().st_size > 2048:
            print(f"[SKIP] {item['id']:14s} (already mastered)")
            continue
        to_run.append(item)

    print(
        f"Generating {len(to_run)} clips for {args.opponent} "
        f"(workers={args.workers}, anchor={args.anchor.name})...",
        flush=True,
    )
    t_start = time.time()
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        futs = [
            pool.submit(
                generate_one,
                item,
                pack["persona"],
                pack["style_hint"],
                api_key,
                anchor_data_uri,
                raw_dir,
                out_dir,
            )
            for item in to_run
        ]
        for fut in concurrent.futures.as_completed(futs):
            res = fut.result()
            report_map[res["id"]] = res

    ordered = [report_map[m["id"]] for m in manifest if m["id"] in report_map]
    failed = [r for r in ordered if not r.get("ok")]
    total_billed_sec = sum(int(r.get("billed_sec", 0)) for r in ordered if r.get("ok"))
    total_ogg_sec = sum(float(r.get("ogg_duration_sec", 0.0)) for r in ordered if r.get("ok"))
    est_rmb = total_billed_sec / 60.0

    report = {
        "model": MODEL_ID,
        "opponent": args.opponent,
        "anchor": str(args.anchor),
        "total_manifest": len(manifest),
        "completed": len([r for r in ordered if r.get("ok")]),
        "failed": len(failed),
        "total_billed_sec": total_billed_sec,
        "total_ogg_sec": round(total_ogg_sec, 2),
        "estimated_rmb": round(est_rmb, 2),
        "elapsed_sec": round(time.time() - t_start, 1),
        "clips": ordered,
    }
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")

    print(
        f"\nDONE in {report['elapsed_sec']}s | ok={report['completed']}/{len(manifest)} "
        f"| failed={report['failed']} | ogg_total={report['total_ogg_sec']}s "
        f"| billed={total_billed_sec}s (~¥{est_rmb:.2f})",
        flush=True,
    )
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
