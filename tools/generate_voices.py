#!/usr/bin/env python3
"""
Offline voiceover generator & masterer for Chinese 8-Ball Simulator.
Reads ARK_API_KEY strictly from project .env in memory (never prints/logs it),
clones the approved Version-B female billiard-hall coach anchor via Volcengine Ark
doubao-seed-audio-1-5-261128 (`role: reference_audio`), and masters clean dry
mono Ogg Vorbis clips into godot/assets/audio/voice/.
"""

import argparse
import base64
import concurrent.futures
import json
import math
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENV_PATH = ROOT / ".env"
OUT_DIR = ROOT / "godot" / "assets" / "audio" / "voice"
DEFAULT_SCRATCH = Path(
    "/Users/hehongyu/.t3/userdata/providers/antigravity/"
    "ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/"
    "antigravity-acp/brain/4e5351e2-b1ee-46d1-81e4-b402bacac3fc/scratch"
)
DEFAULT_ANCHOR = DEFAULT_SCRATCH / "voice_anchor_girl_clean.wav"
RAW_DIR = DEFAULT_SCRATCH / "voice_raw"
REPORT_PATH = DEFAULT_SCRATCH / "voice_generation_report.json"

MODEL_ID = "doubao-seed-audio-1-5-261128"
ENDPOINT = "https://ark.cn-beijing.volces.com/api/v3/contents/generations"

# 76 lines: 15 Stage Sand-Table Briefings + 39 dynamic interactive lines + 12 PVE match lines + 10 LAN PVP match lines
VOICE_MANIFEST = [
    # ------------------------------------------------------------------
    # 15 Stage Sand-Table Coach Briefings (L1 - L12, H1 - H3)
    # ------------------------------------------------------------------
    {
        "id": "stage_L1",
        "category": "stage",
        "mood": "热情明快、亲切带点小机灵的台球陪练教学口吻，语速利落清晰",
        "text": "老板，第一关咱拿直线定杆热热身！星牌圆弧袋口可挑食了，千万别瞎发力，击球点稍微压一点低杆，顺着直线稳稳推出去，把白球定在原地就行！",
    },
    {
        "id": "stage_L2",
        "category": "stage",
        "mood": "热情明快、亲切自然的台球陪练教学口吻，语速利落清晰",
        "text": "这关练最经典的三十度切球！别盯着目标球硬看，找准它背后那颗半透明假想球，中杆中等力度稳稳送进去，白球会自己乖乖滚回中台哦！",
    },
    {
        "id": "stage_L3",
        "category": "stage",
        "mood": "元气活泼、带着鼓励的台球陪练教学口吻，语速明快清晰",
        "text": "纯中杆可不够用啦，咱得上点高杆前旋！把击球点往上抬高，柔和地把三号球推向右下底袋，看白球借着前旋拐个弯，直接溜进黄金叫位区！",
    },
    {
        "id": "stage_L4",
        "category": "stage",
        "mood": "爽朗机灵、带点调侃笑意的台球陪练教学口吻，语速利落清晰",
        "text": "帅气的低杆拉杆来咯！这杆击球点果断往下压，穿透发力把四号推进去，白球一撞完就会帅气倒车，直接退回后方的金圈里，可别打呲啦！",
    },
    {
        "id": "stage_L5",
        "category": "stage",
        "mood": "机灵俏皮、提醒细节的台球陪练教学口吻，语速利落清晰",
        "text": "进中级啦！中式八球的中袋最爱吐球，大力出奇迹在这儿可不好使。中杆稳稳瞄准假想球，轻轻柔柔把五号送进去，别去碰袋口圆角！",
    },
    {
        "id": "stage_L6",
        "category": "stage",
        "mood": "爽快专业又接地气的台球陪练教学口吻，语速利落清晰",
        "text": "好家伙，五十度大角度薄切！切越薄球面摩擦越容易把球带厚，所以要比假想球再瞄薄那么一丢丢，中杆干脆出杆，让六号空心钻进去！",
    },
    {
        "id": "stage_L7",
        "category": "stage",
        "mood": "兴奋带劲、讲解干货的台球陪练教学口吻，语速明快清晰",
        "text": "重头戏来咯，顺塞吃库走位！这杆果断加左塞配一点高杆，中等偏大力切进七号，看白球一碰库边像踩了油门一样加速延伸，直接绕进上方金圈！",
    },
    {
        "id": "stage_L8",
        "category": "stage",
        "mood": "爽朗利落、对比讲解的台球陪练教学口吻，语速明快清晰",
        "text": "一模一样的球型，这回咱换反塞！给白球加右塞配一点高杆，切进九号后白球碰库就像踩了急刹车，乖乖定在右半区，顺反塞一对比立马开窍！",
    },
    {
        "id": "stage_L9",
        "category": "stage",
        "mood": "认真带点俏皮叮嘱的台球陪练教学口吻，语速利落清晰",
        "text": "高级班开课！白球贴死库边，球杆只能高高抬起来打。这会儿千万别手滑加左右塞，不然白球会直接拐弯跑偏！稳住纯中杆，长台送十号进袋！",
    },
    {
        "id": "stage_L10",
        "category": "stage",
        "mood": "神秘又得意地分享绝招的台球陪练口吻，语速明快清晰",
        "text": "教你一招高手秘籍，强侧塞齿轮搓球！给白球加上强右塞，微微修正让点，柔和推出去，用接触面的旋转摩擦生生把十一号球拽进袋口中心！",
    },
    {
        "id": "stage_L11",
        "category": "stage",
        "mood": "机灵俏皮、胸有成竹的台球陪练教学口吻，语速利落清晰",
        "text": "哎呀，黑八把直线路封死啦，可千万别误进黑八！把右下底袋往对面上库做个镜像，中杆稳稳一翻，让十二号球绕开黑八，反弹钻进底袋！",
    },
    {
        "id": "stage_L12",
        "category": "stage",
        "mood": "爽快机灵、点拨思路的台球陪练教学口吻，语速利落清晰",
        "text": "组合传球来啦！别光盯着二号球发愁，把前面的一号球当成临时白球，找准它撞向二号进袋的点，中杆干脆借力一传，二号球直接空心落袋！",
    },
    {
        "id": "stage_H1",
        "category": "stage",
        "mood": "热血带感又利落的台球陪练解说口吻，充满期待感，语速明快",
        "text": "传奇名局登场！黑八就在袋口，却被十四号死死挡住，先碰十四号就犯规。把杆尾抬高到三十度，强右塞配一点低杆果断扎出去，划道香蕉弧线绝杀黑八！",
    },
    {
        "id": "stage_H2",
        "category": "stage",
        "mood": "激昂带感又利落的台球陪练解说口吻，语速明快清晰",
        "text": "大师赛决胜局经典走位！切进十三号的同时，白球得吃够两库穿越全桌绕开障碍球。左顺塞配高杆大胆发力，看白球满场飞奔停进对面金圈！",
    },
    {
        "id": "stage_H3",
        "category": "stage",
        "mood": "热血起哄又爽朗鼓励的台球陪练解说口吻，语速明快清晰",
        "text": "世锦赛收官局，两杆连清夺冠！第一杆用高杆轻轻切进十四号，顺势给黑八留个舒服斜角；第二杆中杆稳稳收掉黑八，拿下这关你就是球厅大哥！",
    },

    # ------------------------------------------------------------------
    # Normal Pot Celebrations (pot_1 - pot_6)
    # ------------------------------------------------------------------
    {
        "id": "pot_1",
        "category": "pot",
        "mood": "开心爽朗、真诚夸赞的年轻女孩口吻，语速轻快有活力",
        "text": "漂亮！这杆丝滑得不像话，老板大气！",
    },
    {
        "id": "pot_2",
        "category": "pot",
        "mood": "俏皮打趣又佩服的年轻女孩口吻，带笑意、语速轻快",
        "text": "稳了稳了！这准度，今天台费给你打折我都信！",
    },
    {
        "id": "pot_3",
        "category": "pot",
        "mood": "惊喜痛快、清脆利落的年轻女孩口吻",
        "text": "嚯，空心入袋！听着这声音都解压！",
    },
    {
        "id": "pot_4",
        "category": "pot",
        "mood": "爽快夸奖、带点起哄劲儿的年轻女孩口吻",
        "text": "可以啊哥，这手感越来越烫啦！",
    },
    {
        "id": "pot_5",
        "category": "pot",
        "mood": "元气干脆、加油助威的年轻女孩口吻",
        "text": "漂亮漂亮，就按这个节奏继续收割！",
    },
    {
        "id": "pot_6",
        "category": "pot",
        "mood": "机灵俏皮、竖大拇指夸赞的年轻女孩口吻",
        "text": "哟，行家一出手就知有没有，进得真干净！",
    },

    # ------------------------------------------------------------------
    # Great / Bank / Combo / Multi-pot / 3-Star Celebrations (great_1 - great_5)
    # ------------------------------------------------------------------
    {
        "id": "great_1",
        "category": "great",
        "mood": "超级兴奋激动、满脸崇拜地欢呼的年轻女孩口吻",
        "text": "哇塞！神仙球啊哥，全场起立给你鼓掌！",
    },
    {
        "id": "great_2",
        "category": "great",
        "mood": "又惊又笑、不可思议地调侃夸赞的年轻女孩口吻",
        "text": "绝了绝了，这都能进？你是不是偷偷拜过师啊！",
    },
    {
        "id": "great_3",
        "category": "great",
        "mood": "超开心起哄、豪爽祝贺的年轻女孩口吻",
        "text": "满分拿下！老板牛啊，今天这张台子归你了！",
    },
    {
        "id": "great_4",
        "category": "great",
        "mood": "惊艳又搞笑、元气爆棚的年轻女孩口吻",
        "text": "天哪，这杆秀翻了！帅得我差点把巧粉扔了！",
    },
    {
        "id": "great_5",
        "category": "great",
        "mood": "热血捧场、响亮爽朗的年轻女孩口吻",
        "text": "一杆封神！今天球厅的MVP必须颁给你！",
    },

    # ------------------------------------------------------------------
    # Cue Ball Scratch / 洗袋嘲讽 (scratch_1 - scratch_4)
    # ------------------------------------------------------------------
    {
        "id": "scratch_1",
        "category": "scratch",
        "mood": "忍俊不禁、善意嘲讽调侃的机灵女孩口吻，语调俏皮上扬",
        "text": "哎哟喂，白球比目标球还着急下班啊？",
    },
    {
        "id": "scratch_2",
        "category": "scratch",
        "mood": "笑着善意吐槽、接地气又可爱的台球陪练女孩口吻",
        "text": "哈哈老板，咱这是打目标球，不是送白球回老家啊！",
    },
    {
        "id": "scratch_3",
        "category": "scratch",
        "mood": "俏皮起哄又催着重来的爽快女孩口吻",
        "text": "白球先走一步咯！哎呀摔袋犯规啦，重来重来！",
    },
    {
        "id": "scratch_4",
        "category": "scratch",
        "mood": "一本正经地搞笑吐槽的机灵女孩口吻",
        "text": "好家伙，目标球纹丝不动，白球倒是精准进洞了！",
    },

    # ------------------------------------------------------------------
    # Miss / Jaw Rattle / Wide Miss (miss_1 - miss_5)
    # ------------------------------------------------------------------
    {
        "id": "miss_1",
        "category": "miss",
        "mood": "又惋惜又好笑、俏皮逗乐的台球陪练女孩口吻",
        "text": "哎呀妈呀，差点给袋口拜个早年，就差一头发丝！",
    },
    {
        "id": "miss_2",
        "category": "miss",
        "mood": "机灵俏皮地学袋口说话、带着善意提醒的女孩口吻",
        "text": "吐球啦！星牌圆弧袋口说了，力气太大，概不接待！",
    },
    {
        "id": "miss_3",
        "category": "miss",
        "mood": "好笑又善意嘲讽、嘴快机灵的台球厅女孩口吻",
        "text": "好家伙，这一杆瞄的不会是隔壁桌吧？",
    },
    {
        "id": "miss_4",
        "category": "miss",
        "mood": "遗憾中带着爽快鼓励的年轻女孩口吻",
        "text": "啧，差一点点运气！别灰心，下杆稳稳进！",
    },
    {
        "id": "miss_5",
        "category": "miss",
        "mood": "憋着笑善意揶揄又给建议的机灵女孩口吻",
        "text": "这球偏得有点个性啊老板，咱重新瞄准假想球！",
    },

    # ------------------------------------------------------------------
    # Idle Aiming Nudge / 瞄太久催促揶揄 (idle_1 - idle_5)
    # ------------------------------------------------------------------
    {
        "id": "idle_1",
        "category": "idle",
        "mood": "俏皮催促、带着笑意揶揄的台球厅陪练女孩口吻",
        "text": "哥，再瞄下去球台都要长蘑菇啦，快出杆吧！",
    },
    {
        "id": "idle_2",
        "category": "idle",
        "mood": "机灵逗趣、开玩笑催促的台球厅女孩口吻",
        "text": "老板，台费按分钟算的哈，别光盯着球谈恋爱呀！",
    },
    {
        "id": "idle_3",
        "category": "idle",
        "mood": "爽快打气又带着搞笑催促的年轻女孩口吻",
        "text": "这杆算得比微积分还久呢，手别抖，干就完了！",
    },
    {
        "id": "idle_4",
        "category": "idle",
        "mood": "俏皮拍肩膀喊醒的感觉、活泼逗趣的女孩口吻",
        "text": "喂喂喂，睡着啦？目标球都等你等困了，冲！",
    },
    {
        "id": "idle_5",
        "category": "idle",
        "mood": "笑着善意揶揄又鼓励果断出杆的年轻女孩口吻",
        "text": "瞄这么久是要打进下一局吗？相信直觉，推它！",
    },

    # ------------------------------------------------------------------
    # Shot-Type Matched Pot Reactions (14 lines)
    # ------------------------------------------------------------------
    # 擦角进袋 (pot_jaw_kiss)
    {
        "id": "pot_jaw_kiss_1",
        "category": "pot_jaw_kiss",
        "mood": "俏皮爽朗、带着松一口气笑意的年轻女孩口吻，语速轻快",
        "text": "擦着袋角溜进去啦，有惊无险，稳稳拿下！",
    },
    {
        "id": "pot_jaw_kiss_2",
        "category": "pot_jaw_kiss",
        "mood": "开心打趣、接地气又可爱的台球厅女孩口吻，语速轻快",
        "text": "哈哈，袋角帮了个小忙，进袋就是好球！",
    },
    {
        "id": "pot_jaw_kiss_3",
        "category": "pot_jaw_kiss",
        "mood": "机灵夸赞、带着笑意的年轻女孩口吻，语速轻快利落",
        "text": "蹭了下边儿照样进，老板这运气和准头都在线呀！",
    },
    # 晃袋险进 (pot_jaw_rattle)
    {
        "id": "pot_jaw_rattle_1",
        "category": "pot_jaw_rattle",
        "mood": "又惊又笑、拍着胸口松口气的活泼女孩口吻，生动有趣",
        "text": "哎哟我的天，袋口晃了半天总算掉进去了，吓我一跳！",
    },
    {
        "id": "pot_jaw_rattle_2",
        "category": "pot_jaw_rattle",
        "mood": "忍俊不禁、俏皮调侃的台球厅女孩口吻，带笑意",
        "text": "哈哈，这球在袋口犹豫半天还是给老板面子了！",
    },
    {
        "id": "pot_jaw_rattle_3",
        "category": "pot_jaw_rattle",
        "mood": "夸张搞笑又替老板捏把汗的元气女孩口吻",
        "text": "星牌袋口差点没吐出来，还好惊险落袋，心脏受不了啦！",
    },
    # 翻袋进袋 (pot_bank)
    {
        "id": "pot_bank_1",
        "category": "pot_bank",
        "mood": "超级惊叹、满眼崇拜夸赞的年轻女孩口吻，语速清脆",
        "text": "哇，这库边角度算得也太绝了吧，活体几何大师啊！",
    },
    {
        "id": "pot_bank_2",
        "category": "pot_bank",
        "mood": "又惊又佩服、带点俏皮打趣的年轻女孩口吻",
        "text": "翻袋都能进得这么准，老板你脑子里装了反射镜吧！",
    },
    # 借力传球/折射 (pot_combo)
    {
        "id": "pot_combo_1",
        "category": "pot_combo",
        "mood": "兴奋喝彩、爽快佩服的年轻女孩口吻",
        "text": "隔山打牛都能打成，老板这传球路线太秀啦！",
    },
    {
        "id": "pot_combo_2",
        "category": "pot_combo",
        "mood": "惊艳又俏皮夸奖的年轻女孩口吻",
        "text": "借力打力玩得溜啊，这颗球走得跟长了眼睛似的！",
    },
    # 开球炸进 (pot_break)
    {
        "id": "pot_break_1",
        "category": "pot_break",
        "mood": "元气满满、开门红欢呼的年轻女孩口吻，语速明快",
        "text": "开球就下球！今天这手气开门红，直接起飞！",
    },
    {
        "id": "pot_break_2",
        "category": "pot_break",
        "mood": "豪爽解气、开心鼓掌的年轻女孩口吻",
        "text": "哇塞，这一杆开球真解气，一上来就有球落袋！",
    },
    # 手感火热/连杆升级 (pot_hot)
    {
        "id": "pot_hot_1",
        "category": "pot_hot",
        "mood": "热血沸腾、兴奋起哄的年轻女孩口吻，极富活力",
        "text": "球杆都要冒烟啦！哥你今天这手感简直开了挂！",
    },
    {
        "id": "pot_hot_2",
        "category": "pot_hot",
        "mood": "超燃打气、全场欢呼般的年轻女孩口吻",
        "text": "连杆停不下来了！球厅今天全员给你打Call！",
    },

    # ------------------------------------------------------------------
    # PVE Match Mode — Coach vs. Player Interactive Lines (12 lines)
    # ------------------------------------------------------------------
    # 开局互动（3 条，按难度区分）
    {
        "id": "pve_start_easy",
        "category": "pve_start",
        "mood": "俏皮轻松、带着暖心笑意邀请切磋的年轻女孩口吻",
        "text": "好呀老板，咱轻松打一局！我稍微让着你点，别客气，你先开球！",
    },
    {
        "id": "pve_start_medium",
        "category": "pve_start",
        "mood": "干练自信、带点小挑衅的台球高手女孩口吻，语速明快",
        "text": "认真局来咯！这回我可不放水啦，输的人请喝冰美式，开球吧！",
    },
    {
        "id": "pve_start_hard",
        "category": "pve_start",
        "mood": "气场全开、职业选手般飒爽自信又带点笑意的女孩口吻",
        "text": "大师级对决开启！抓紧每一次机会哦老板，漏球我可是会一杆清台的！",
    },
    # 小妹回合接管（2 条）
    {
        "id": "pve_ai_turn_1",
        "category": "pve_ai_turn",
        "mood": "元气干脆、摩拳擦掌准备上台的女孩口吻",
        "text": "轮到我上场啦！老板先站旁边观战，看我表演！",
    },
    {
        "id": "pve_ai_turn_2",
        "category": "pve_ai_turn",
        "mood": "机灵俏皮、笑着接过球权的女孩口吻",
        "text": "谢谢老板送的机会，这颗球我就不客气收下咯！",
    },
    # 小妹打进得意（2 条）
    {
        "id": "pve_ai_pot_1",
        "category": "pve_ai_pot",
        "mood": "开心小得意、俏皮挑眉夸自己的女孩口吻",
        "text": "嘿嘿，进啦！我这手感今天也在线，继续连杆！",
    },
    {
        "id": "pve_ai_pot_2",
        "category": "pve_ai_pot",
        "mood": "爽朗得意、带着小骄傲调侃老板的女孩口吻",
        "text": "稳稳落袋！老板是不是开始有点压力啦？",
    },
    # 小妹打偏懊恼（2 条）
    {
        "id": "pve_ai_miss_1",
        "category": "pve_ai_miss",
        "mood": "有点小懊恼又忍不住笑出声的可爱女孩口吻",
        "text": "哎呀差一点点！手滑了手滑了，球权还你！",
    },
    {
        "id": "pve_ai_miss_2",
        "category": "pve_ai_miss",
        "mood": "大方认栽、吐舌头俏皮调侃的女孩口吻",
        "text": "完蛋，袋口跟我作对！老板你快上，别手软！",
    },
    # 玩家犯规小妹拿自由球（1 条）
    {
        "id": "pve_player_foul_1",
        "category": "pve_foul",
        "mood": "忍俊不禁、捡到大便宜般开心调侃的女孩口吻",
        "text": "哇，犯规送我全场自由球呀？那我可得好好摆个舒服角度咯！",
    },
    # 赛局胜负结算（2 条）
    {
        "id": "pve_win_player",
        "category": "pve_result",
        "mood": "佩服又开心、由衷鼓掌祝贺老板获胜的爽朗女孩口吻",
        "text": "服了服了！老板这杆法太硬核啦，这局算你赢，下局我必赢回来！",
    },
    {
        "id": "pve_win_ai",
        "category": "pve_result",
        "mood": "超级开心欢呼、俏皮得意又不失可爱的年轻女孩口吻",
        "text": "耶，这局我拿下啦！老板别气馁，再来一局找回场子呀！",
    },

    # ------------------------------------------------------------------
    # LAN PVP Match Mode — Local vs. Remote Opponent Lines (10 lines)
    # ------------------------------------------------------------------
    {
        "id": "pvp_your_turn_1",
        "category": "pvp",
        "mood": "热情明快、亲切俏皮的年轻台球陪练女孩口吻，提醒玩家轮到他出杆，清晰自然有活力",
        "text": "轮到你啦，上台展现真正的技术吧！",
    },
    {
        "id": "pvp_your_turn_2",
        "category": "pvp",
        "mood": "元气干脆、充满鼓励感的年轻台球陪练女孩口吻，清晰利落",
        "text": "该你出杆咯，稳住准度，一杆清台！",
    },
    {
        "id": "pvp_your_turn_3",
        "category": "pvp",
        "mood": "机灵甜美、带着加油打气笑意的年轻台球陪练女孩口吻，清晰自然",
        "text": "轮到你了老板，这把看好你哦！",
    },
    {
        "id": "pvp_your_turn_bih",
        "category": "pvp",
        "mood": "惊喜俏皮、替玩家开心起哄的年轻台球陪练女孩口吻，清晰明快",
        "text": "对方犯规送大礼！轮到你啦，自由球随便摆！",
    },
    {
        "id": "pvp_opp_turn_1",
        "category": "pvp",
        "mood": "轻松幽默、带着闲聊笑意的年轻台球陪练女孩口吻，语速舒缓自然",
        "text": "换对手上台啦，先喝口茶看他怎么打。",
    },
    {
        "id": "pvp_opp_turn_2",
        "category": "pvp",
        "mood": "俏皮调侃、替玩家捏把汗的年轻台球陪练女孩口吻，清晰自然",
        "text": "轮到对方击球，希望他别一杆清台哟。",
    },
    {
        "id": "pvp_match_start_you",
        "category": "pvp",
        "mood": "热血活泼、充满比赛仪式感的年轻台球陪练女孩口吻，清晰明快",
        "text": "联机对战开始！这局你先开球，来个开门红！",
    },
    {
        "id": "pvp_match_start_opp",
        "category": "pvp",
        "mood": "活泼带劲、提醒玩家保持专注的年轻台球陪练女孩口吻，清晰明快",
        "text": "联机对战开始！对手先开球，盯紧球型准备接手！",
    },
    {
        "id": "pvp_win",
        "category": "pvp",
        "mood": "超级开心激动、豪爽欢呼祝贺的年轻台球陪练女孩口吻",
        "text": "漂亮！拿下对手，这局你就是球房之王！",
    },
    {
        "id": "pvp_lose",
        "category": "pvp",
        "mood": "温柔俏皮、鼓励玩家再来一局翻盘的年轻台球陪练女孩口吻",
        "text": "哎呀差点就翻盘了，别服气，再来一局找回场子！",
    },
]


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


def build_prompt(item: dict) -> str:
    return (
        "严格克隆参考音频中女孩的声线、音色、语龄和纯净录音棚近讲干声质感。"
        "标准普通话，绝不要任何背景音乐、不要房间回声、不要台球撞击声或环境杂音，也不要刻意大口吸气声。"
        f"请用{item['mood']}，自然连贯、清晰口语化地说出下面这段台词："
        f"“{item['text']}”"
    )


def master_to_ogg(raw_wav: Path, out_ogg: Path) -> float:
    """High-pass 65Hz, trim leading/trailing dead air safely, normalize -16 LUFS, encode Ogg Vorbis."""
    out_ogg.parent.mkdir(parents=True, exist_ok=True)
    # Two-stage safety: trim leading silence leaving 30ms onset, trim trailing silence leaving 50ms tail,
    # normalize loudness to -16 LUFS so all 40 clips sit at uniform volume in Godot.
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
    cmd = [
        "ffmpeg",
        "-y",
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
        "-loglevel",
        "error",
    ]
    subprocess.run(cmd, check=True)
    probe = subprocess.check_output(
        [
            "ffprobe",
            "-v",
            "error",
            "-show_entries",
            "format=duration",
            "-of",
            "default=noprint_wrappers=1:nokey=1",
            str(out_ogg),
        ],
        text=True,
    ).strip()
    return float(probe) if probe else 0.0


def generate_one(item: dict, api_key: str, anchor_data_uri: str, retries: int = 3) -> dict:
    cid = item["id"]
    raw_wav = RAW_DIR / f"{cid}.wav"
    out_ogg = OUT_DIR / f"{cid}.ogg"

    payload = {
        "model": MODEL_ID,
        "content": [
            {"type": "text", "text": build_prompt(item)},
            {
                "type": "audio_url",
                "role": "reference_audio",
                "audio_url": {"url": anchor_data_uri},
            },
        ],
    }
    data = json.dumps(payload).encode("utf-8")

    last_err = None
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
            RAW_DIR.mkdir(parents=True, exist_ok=True)
            urllib.request.urlretrieve(audio_url, raw_wav)
            ogg_dur = master_to_ogg(raw_wav, out_ogg)
            usage = body.get("usage", {})
            dur_ms = int(usage.get("duration_ms", 0))
            final_ms = int(usage.get("final_duration_ms", 0))
            billed_sec = math.ceil(dur_ms / 1000.0) if dur_ms > 0 else math.ceil(ogg_dur)
            elapsed = time.time() - t0
            print(
                f"[OK] {cid:10s} | raw={final_ms/1000.0:5.2f}s | ogg={ogg_dur:5.2f}s "
                f"| billed={billed_sec:2d}s (~¥{billed_sec/60.0:.3f}) | api={elapsed:.1f}s",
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
            print(f"[WARN] {cid} attempt {attempt}/{retries} failed: {last_err[:180]}", flush=True)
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
    parser = argparse.ArgumentParser(description="Batch generate & master Chinese 8-Ball voiceovers.")
    parser.add_argument("--anchor", type=Path, default=DEFAULT_ANCHOR, help="Path to clean dry WAV anchor")
    parser.add_argument("--workers", type=int, default=4, help="Parallel API worker count")
    parser.add_argument("--resume", action="store_true", help="Skip clips whose output .ogg already exists")
    parser.add_argument("--only", type=str, default="", help="Comma-separated clip IDs to generate")
    parser.add_argument("--remaster-only", action="store_true", help="Re-run ffmpeg mastering from existing raw WAVs")
    args = parser.parse_args()

    only_set = {x.strip() for x in args.only.split(",") if x.strip()} if args.only else set()
    targets = [m for m in VOICE_MANIFEST if (not only_set or m["id"] in only_set)]
    if not targets:
        print("No matching clips in manifest.", file=sys.stderr)
        return 1

    if args.remaster_only:
        for item in targets:
            raw_wav = RAW_DIR / f"{item['id']}.wav"
            out_ogg = OUT_DIR / f"{item['id']}.ogg"
            if raw_wav.exists():
                dur = master_to_ogg(raw_wav, out_ogg)
                print(f"[REMASTER] {item['id']:10s} -> {dur:.2f}s ({out_ogg.stat().st_size} B)")
        return 0

    if not args.anchor.exists():
        print(f"Anchor WAV missing: {args.anchor}", file=sys.stderr)
        return 1

    api_key = load_api_key()
    b64 = base64.b64encode(args.anchor.read_bytes()).decode("ascii")
    anchor_data_uri = f"data:audio/wav;base64,{b64}"

    # Load previous report if resuming so totals stay accurate
    report_map = {}
    if REPORT_PATH.exists():
        try:
            prev = json.loads(REPORT_PATH.read_text(encoding="utf-8"))
            for row in prev.get("clips", []):
                report_map[row["id"]] = row
        except Exception:
            pass

    to_run = []
    for item in targets:
        out_ogg = OUT_DIR / f"{item['id']}.ogg"
        if args.resume and out_ogg.exists() and out_ogg.stat().st_size > 2048:
            print(f"[SKIP] {item['id']:10s} (already mastered)")
            continue
        to_run.append(item)

    print(f"Generating {len(to_run)} clips (workers={args.workers}, anchor={args.anchor.name})...", flush=True)
    t_start = time.time()

    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        futs = [pool.submit(generate_one, item, api_key, anchor_data_uri) for item in to_run]
        for fut in concurrent.futures.as_completed(futs):
            res = fut.result()
            report_map[res["id"]] = res

    ordered = [report_map[m["id"]] for m in VOICE_MANIFEST if m["id"] in report_map]
    failed = [r for r in ordered if not r.get("ok")]
    total_billed_sec = sum(int(r.get("billed_sec", 0)) for r in ordered if r.get("ok"))
    total_ogg_sec = sum(float(r.get("ogg_duration_sec", 0.0)) for r in ordered if r.get("ok"))
    est_rmb = total_billed_sec / 60.0

    report = {
        "model": MODEL_ID,
        "total_manifest": len(VOICE_MANIFEST),
        "completed": len([r for r in ordered if r.get("ok")]),
        "failed": len(failed),
        "total_billed_sec": total_billed_sec,
        "total_ogg_sec": round(total_ogg_sec, 2),
        "estimated_rmb": round(est_rmb, 2),
        "elapsed_sec": round(time.time() - t_start, 1),
        "clips": ordered,
    }
    REPORT_PATH.parent.mkdir(parents=True, exist_ok=True)
    REPORT_PATH.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")

    print(
        f"\nDONE in {report['elapsed_sec']}s | ok={report['completed']}/{len(VOICE_MANIFEST)} "
        f"| failed={report['failed']} | ogg_total={report['total_ogg_sec']}s "
        f"| billed={total_billed_sec}s (~¥{est_rmb:.2f})",
        flush=True,
    )
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
