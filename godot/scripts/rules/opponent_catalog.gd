class_name OpponentCatalog
extends RefCounted

## Data-driven Tour opponent persona registry.
## Maps tour_station_id -> rich character profile (live 2.5D portrait assets,
## expression list, accent color, eye calibration, roster card metadata,
## honest ratings, and contextual Chinese voice lines).
## Zero Emoji policy: all UI/subtitle strings strictly use NotoSansSC-safe glyphs.

const OPPONENTS_BY_STATION: Dictionary = {
	"tour_1_casual": {
		"id": "tour_1_huangmao",
		"station_id": "tour_1_casual",
		"display_name": "黄毛阿强",
		"short_name": "阿强",
		"title": "莽撞快攻手",
		"has_live_portrait": true,
		"portrait_dir": "res://assets/textures/portraits/tour_1_huangmao/",
		"depth_map_path": "res://assets/textures/portraits/tour_1_huangmao/depth.png",
		"expressions": ["idle", "taunt", "smug", "focus", "tilted", "rage"],
		"accent_color": Color(1.0, 0.78, 0.22),
		"eye_center_uv": Vector2(0.54, 0.385),
		"voice_dir": "res://assets/audio/voice/opponents/tour_1_huangmao/",
		"archetype_tags": ["暴力快攻", "话痨上头"],
		"quote": "只要大力出奇迹，台球厅就没有我轰不进的球！",
		"stats": {
			"accuracy": 66,
			"offense": 88,
			"position": 52,
			"defense": 25,
		},
		"ai_style": {
			"aggression": 0.92,
			"power_bias": 1.22,
			"safety_threshold": 0.08,
			"shape_weight": 0.35,
			"snooker_weight": 0.10,
			"bank_combo_weight": 0.25,
			"side_pocket_bonus": 1.00,
			"long_pot_bonus": 1.00,
		},
		"voice_lines": [
			{
				"id": "t1_start_1",
				"event": "start",
				"expression": "taunt",
				"subtitle": "哟，新来的？就这杆法还敢来红星厅踢馆？来来来，你先开球，输了请哥喝冰红茶！",
			},
			{
				"id": "t1_start_2",
				"event": "start",
				"expression": "taunt",
				"subtitle": "切，又来个送人头的！哥染这一头黄毛可不是白染的，今天教你什么叫暴力快攻！",
			},
			{
				"id": "t1_taunt_1",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "喂喂喂，兄弟你瞄半天了，要不拿个尺子量量？天都快黑了！",
			},
			{
				"id": "t1_taunt_2",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "哎哟我天，打个球跟绣花似的，犹豫啥呢？怕进不了啊？",
			},
			{
				"id": "t1_taunt_3",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "哥们儿你这瞄准时间比我打完一局都长，快捅吧，我都等困了！",
			},
			{
				"id": "t1_turn_1",
				"event": "ai_turn",
				"expression": "focus",
				"subtitle": "嘿嘿，总算轮到哥了！往边上稍稍，看什么叫大力出奇迹！",
			},
			{
				"id": "t1_turn_2",
				"event": "ai_turn",
				"expression": "taunt",
				"subtitle": "谢了兄弟，留这么大个机会球，哥就不客气笑纳了啊！",
			},
			{
				"id": "t1_pot_1",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "漂亮！空心入袋！怎么样，哥这准头吓着你了吧？",
			},
			{
				"id": "t1_pot_2",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "哈哈进了！轻松拿捏，兄弟你现在手是不是开始抖了？",
			},
			{
				"id": "t1_pot_3",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "就问你帅不帅！红星厅第一快枪手，连杆走起！",
			},
			{
				"id": "t1_miss_1",
				"event": "ai_miss",
				"expression": "rage",
				"subtitle": "我靠！这破袋口绝对歪了！吐我球，妈的真邪门！",
			},
			{
				"id": "t1_miss_2",
				"event": "ai_miss",
				"expression": "rage",
				"subtitle": "卧槽，手滑了！奶奶的刚才谁碰我胳膊了？算你小子走运！",
			},
			{
				"id": "t1_miss_3",
				"event": "ai_miss",
				"expression": "tilted",
				"subtitle": "妈的，就差一毫米！这台呢也太涩了，下次让老板换张新台子！",
			},
			{
				"id": "t1_foul_1",
				"event": "player_foul",
				"expression": "smug",
				"subtitle": "哈哈哈笑死我了！洗袋送自由球，兄弟你是我派来的卧底吧？",
			},
			{
				"id": "t1_foul_2",
				"event": "player_foul",
				"expression": "taunt",
				"subtitle": "哎哟喂，还犯规啊？谢谢老板送的大礼包，这球我随便摆了啊！",
			},
			{
				"id": "t1_opp_pot_1",
				"event": "player_great",
				"expression": "tilted",
				"subtitle": "啧，蒙进去的吧？别得意，我看你能连几杆！",
			},
			{
				"id": "t1_opp_pot_2",
				"event": "player_great",
				"expression": "tilted",
				"subtitle": "卧槽，这球都能进？兄弟你小子藏挺深啊！",
			},
			{
				"id": "t1_win",
				"event": "win_ai",
				"expression": "smug",
				"subtitle": "哈哈哈哈！赢了！服不服？回去再练两年再来红星厅找哥吧！",
			},
			{
				"id": "t1_lose",
				"event": "win_player",
				"expression": "rage",
				"subtitle": "我靠！居然输给你了？！妈的不算不算，刚才灯晃我眼了，有种再来一局！",
			},
		],
	},
	"tour_2_xingpai": {
		"id": "tour_2_wanqing",
		"station_id": "tour_2_xingpai",
		"display_name": "苏晚晴",
		"short_name": "晚晴",
		"title": "攻守均衡派",
		"has_live_portrait": true,
		"portrait_dir": "res://assets/textures/portraits/tour_2_wanqing/",
		"depth_map_path": "res://assets/textures/portraits/tour_2_wanqing/depth.png",
		"expressions": ["idle", "taunt", "smug", "focus", "tilted", "rage"],
		"accent_color": Color(0.95, 0.42, 0.74),
		"eye_center_uv": Vector2(0.54, 0.385),
		"voice_dir": "res://assets/audio/voice/opponents/tour_2_wanqing/",
		"archetype_tags": ["冰美式御姐", "攻守兼备"],
		"quote": "打球别带班味，输了记得请姐姐喝冰美式。",
		"stats": {
			"accuracy": 80,
			"offense": 74,
			"position": 76,
			"defense": 70,
		},
		"ai_style": {
			"aggression": 0.62,
			"power_bias": 0.96,
			"safety_threshold": 0.34,
			"shape_weight": 0.72,
			"snooker_weight": 0.45,
			"bank_combo_weight": 0.60,
			"side_pocket_bonus": 1.25,
			"long_pot_bonus": 0.95,
		},
		"voice_lines": [
			{
				"id": "t2_start_1",
				"event": "start",
				"expression": "taunt",
				"subtitle": "哟，来踢馆啊？打球别带这么重班味，输了请姐姐喝杯冰美式，开球吧。",
			},
			{
				"id": "t2_start_2",
				"event": "start",
				"expression": "taunt",
				"subtitle": "星牌国标八十五毫米袋口，可不像街边那样惯着你，准备好汗流浃背了吗，弟弟？",
			},
			{
				"id": "t2_taunt_1",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "瞄这么久是在球台上写年终总结呢？快出杆吧，我冰美式都快化了。",
			},
			{
				"id": "t2_taunt_2",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "姿势摆得挺像亨德利，怎么半天不动手呀？这把主打一个纯纯观赏吗？",
			},
			{
				"id": "t2_taunt_3",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "姐姐不吃压力，但也经不起你这么磨蹭啊，快推一杆给个痛快吧。",
			},
			{
				"id": "t2_turn_1",
				"event": "ai_turn",
				"expression": "focus",
				"subtitle": "谢谢让座，接下来请欣赏什么叫真正的攻守兼备。",
			},
			{
				"id": "t2_turn_2",
				"event": "ai_turn",
				"expression": "taunt",
				"subtitle": "哎哟，留这么个大空门给我？行吧，那我就不客气收下这份大结果了。",
			},
			{
				"id": "t2_pot_1",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "漂亮，空心入袋！汗流浃背了吧老弟，这手感可还行？",
			},
			{
				"id": "t2_pot_2",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "稳稳拿捏！姐姐出杆主打一个优雅，看你一会儿怎么追。",
			},
			{
				"id": "t2_pot_3",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "连杆起飞！怎么样，是不是开始怀念第一关那个黄毛小伙了？",
			},
			{
				"id": "t2_miss_1",
				"event": "ai_miss",
				"expression": "rage",
				"subtitle": "啧！这袋口今天装了防盗网吧？转两圈还能吐出来，真离谱！",
			},
			{
				"id": "t2_miss_2",
				"event": "ai_miss",
				"expression": "tilted",
				"subtitle": "失策失策，刚才纯粹是在给你留面子，别太得意啊。",
			},
			{
				"id": "t2_miss_3",
				"event": "ai_miss",
				"expression": "rage",
				"subtitle": "气死了！居然差这么一丢丢，这颗球绝对在跟我对着干！",
			},
			{
				"id": "t2_foul_1",
				"event": "player_foul",
				"expression": "smug",
				"subtitle": "哈哈哈，白球跑得比目标球还积极？谢谢弟弟送的自由球大礼包！",
			},
			{
				"id": "t2_foul_2",
				"event": "player_foul",
				"expression": "taunt",
				"subtitle": "哎呀，你这眼神自带避球雷达吗？全场自由球，我可要清台了哦。",
			},
			{
				"id": "t2_opp_pot_1",
				"event": "player_great",
				"expression": "tilted",
				"subtitle": "哟，这球居然给你打进了？行吧，勉强给你来个沈腾鼓掌。",
			},
			{
				"id": "t2_opp_pot_2",
				"event": "player_great",
				"expression": "tilted",
				"subtitle": "有点东西啊，看来今天这杯冰美式没那么好蹭了。",
			},
			{
				"id": "t2_win",
				"event": "win_ai",
				"expression": "smug",
				"subtitle": "拿下！冰美式去冰少糖谢谢，回去多练练走位再来找姐姐玩呀！",
			},
			{
				"id": "t2_lose",
				"event": "win_player",
				"expression": "rage",
				"subtitle": "好吧，我承认刚才说话太大声了！算你狠，这杯冰美式算姐姐请你的！",
			},
		],
	},
	"tour_3_joy_fast": {
		"id": "tour_3_zixuan",
		"station_id": "tour_3_joy_fast",
		"display_name": "林子轩",
		"short_name": "子轩",
		"title": "长台走位快枪",
		"has_live_portrait": true,
		"portrait_dir": "res://assets/textures/portraits/tour_3_zixuan/",
		"depth_map_path": "res://assets/textures/portraits/tour_3_zixuan/depth.png",
		"expressions": ["idle", "taunt", "smug", "focus", "tilted", "rage"],
		"accent_color": Color(0.24, 0.88, 1.0),
		"eye_center_uv": Vector2(0.54, 0.385),
		"voice_dir": "res://assets/audio/voice/opponents/tour_3_zixuan/",
		"archetype_tags": ["极速快呢", "几何学霸"],
		"quote": "长台进袋是基础，白球走位必须精确到毫米。",
		"stats": {
			"accuracy": 84,
			"offense": 86,
			"position": 90,
			"defense": 58,
		},
		"ai_style": {
			"aggression": 0.76,
			"power_bias": 1.00,
			"safety_threshold": 0.30,
			"shape_weight": 1.45,
			"snooker_weight": 0.35,
			"bank_combo_weight": 0.75,
			"side_pocket_bonus": 1.00,
			"long_pot_bonus": 1.20,
		},
		"voice_lines": [
			{
				"id": "t3_start_1",
				"event": "start",
				"expression": "taunt",
				"subtitle": "欢迎来到极速快呢赛场！提醒一句，这里滚阻极低，大力莽夫只会让白球离家出走。",
			},
			{
				"id": "t3_start_2",
				"event": "start",
				"expression": "taunt",
				"subtitle": "八十四毫米快呢台，讲究几何精度和走位理解，你先开球，让我看看你的上限。",
			},
			{
				"id": "t3_taunt_1",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "兄弟，你这算角度算得比我跑模拟还久，微积分都解完了还不打吗？",
			},
			{
				"id": "t3_taunt_2",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "快点吧，再犹豫下去台呢上的灰都要落厚一毫米了，直接出杆！",
			},
			{
				"id": "t3_taunt_3",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "别纠结了，你这走位本来也是全靠缘分，随便推一杆算了。",
			},
			{
				"id": "t3_turn_1",
				"event": "ai_turn",
				"expression": "focus",
				"subtitle": "计算完毕，误差零点一毫米！看好了，长台连杆教学现在开始。",
			},
			{
				"id": "t3_turn_2",
				"event": "ai_turn",
				"expression": "taunt",
				"subtitle": "这么完美的直线球型都漏给我？看来优势在我，接管台面！",
			},
			{
				"id": "t3_pot_1",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "精准入袋！入射角等于反射角，这就是顶级理解，懂吗？",
			},
			{
				"id": "t3_pot_2",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "长台一穿到底！我的走位很曼妙吧？请把膜拜打在公屏上！",
			},
			{
				"id": "t3_pot_3",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "丝滑叫位！快呢台在高手手里就是冰上芭蕾，下一颗！",
			},
			{
				"id": "t3_miss_1",
				"event": "ai_miss",
				"expression": "rage",
				"subtitle": "不可能！这完全不符合牛顿力学！绝对是这块快呢摩擦力有毛病！",
			},
			{
				"id": "t3_miss_2",
				"event": "ai_miss",
				"expression": "rage",
				"subtitle": "卧槽，袋口量子坍缩了？！我算好的线路怎么能吐球啊，太抽象了！",
			},
			{
				"id": "t3_miss_3",
				"event": "ai_miss",
				"expression": "tilted",
				"subtitle": "咳，刚才只是测试一下库边弹性系数，不算失误，真不算！",
			},
			{
				"id": "t3_foul_1",
				"event": "player_foul",
				"expression": "smug",
				"subtitle": "哈哈，白球直接跳水！你这是给母球做心肺复苏呢？自由球我收下了！",
			},
			{
				"id": "t3_foul_2",
				"event": "player_foul",
				"expression": "taunt",
				"subtitle": "犯规送礼？你这操作挺抽象啊，正好省得我算解球公式了！",
			},
			{
				"id": "t3_opp_pot_1",
				"event": "player_great",
				"expression": "tilted",
				"subtitle": "什么？！这角度你蒙进去的吧？我公式里可没算到你这么离谱！",
			},
			{
				"id": "t3_opp_pot_2",
				"event": "player_great",
				"expression": "tilted",
				"subtitle": "嘶，有点东西啊，这杆加塞走位居然没跑飞，让我重新评估一下你。",
			},
			{
				"id": "t3_win",
				"event": "win_ai",
				"expression": "smug",
				"subtitle": "几何学的完胜！快呢台玩的是脑子，回去把物理书多翻两遍再来挑战吧！",
			},
			{
				"id": "t3_lose",
				"event": "win_player",
				"expression": "rage",
				"subtitle": "不是，这科学吗？！我精心设计的连杆路线居然输了？不行，一定是空调风速干扰了我！",
			},
		],
	},
	"tour_4_vintage_nap": {
		"id": "tour_4_laozhou",
		"station_id": "tour_4_vintage_nap",
		"display_name": "周爷",
		"short_name": "周爷",
		"title": "控局防守大师",
		"has_live_portrait": true,
		"portrait_dir": "res://assets/textures/portraits/tour_4_laozhou/",
		"depth_map_path": "res://assets/textures/portraits/tour_4_laozhou/depth.png",
		"expressions": ["idle", "taunt", "smug", "focus", "tilted", "rage"],
		"accent_color": Color(0.92, 0.64, 0.28),
		"eye_center_uv": Vector2(0.54, 0.385),
		"voice_dir": "res://assets/audio/voice/opponents/tour_4_laozhou/",
		"archetype_tags": ["顺逆毛老炮", "铁血斯诺克"],
		"quote": "小伙子别急，先让大爷喝口枸杞茶，再给你做个死斯诺克。",
		"stats": {
			"accuracy": 91,
			"offense": 68,
			"position": 88,
			"defense": 96,
		},
		"ai_style": {
			"aggression": 0.42,
			"power_bias": 0.88,
			"safety_threshold": 0.58,
			"shape_weight": 0.90,
			"snooker_weight": 1.55,
			"bank_combo_weight": 0.45,
			"side_pocket_bonus": 1.05,
			"long_pot_bonus": 0.90,
		},
		"voice_lines": [
			{
				"id": "t4_start_1",
				"event": "start",
				"expression": "taunt",
				"subtitle": "小伙子，八十一毫米紧袋配顺逆毛绒呢，这儿可不兴瞎猛干，先让大爷喝口枸杞茶！",
			},
			{
				"id": "t4_start_2",
				"event": "start",
				"expression": "taunt",
				"subtitle": "年轻人火气旺啊！来来来，今天大爷教你什么叫贴库防守，包你打得不烧心！",
			},
			{
				"id": "t4_taunt_1",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "哎哟喂，瞄半天啦？再不出杆大爷保温杯里的枸杞都要泡烂了！",
			},
			{
				"id": "t4_taunt_2",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "别纠结了小伙子，你这球顺毛逆毛分清了吗？磨蹭到天亮也进不了啊。",
			},
			{
				"id": "t4_taunt_3",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "年轻人要学会爱你老己，实在不会打就认输吧，别难为自己啦！",
			},
			{
				"id": "t4_turn_1",
				"event": "ai_turn",
				"expression": "focus",
				"subtitle": "轮到老头子上手咯！稳扎稳打，看我怎么把局势给你锁死。",
			},
			{
				"id": "t4_turn_2",
				"event": "ai_turn",
				"expression": "taunt",
				"subtitle": "嘿嘿，这球漏得真讲究！大爷最喜欢教年轻人做人，瞧好吧！",
			},
			{
				"id": "t4_pot_1",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "进了！姜还是老的辣吧？顺毛轻推丝滑入袋，学着点儿！",
			},
			{
				"id": "t4_pot_2",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "稳当！大爷打球主打一个不慌不忙，小伙子你汗流浃背了吧？",
			},
			{
				"id": "t4_pot_3",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "嘿嘿，这杆走位舒坦！大爷的杆法，那叫一个老道不烧心！",
			},
			{
				"id": "t4_miss_1",
				"event": "ai_miss",
				"expression": "rage",
				"subtitle": "哎呀我去！这逆毛怎么这么粘球？！差点给我老腰闪了，真晦气！",
			},
			{
				"id": "t4_miss_2",
				"event": "ai_miss",
				"expression": "rage",
				"subtitle": "呸！八十一毫米紧袋连我这老主顾都卡？换根巧粉再战！",
			},
			{
				"id": "t4_miss_3",
				"event": "ai_miss",
				"expression": "tilted",
				"subtitle": "咳，老花眼稍微晃了一下，没事，这球形你也未必好打！",
			},
			{
				"id": "t4_foul_1",
				"event": "player_foul",
				"expression": "smug",
				"subtitle": "哈哈哈！大力出奇迹？大力出的是买单机！谢谢小伙子送的自由球！",
			},
			{
				"id": "t4_foul_2",
				"event": "player_foul",
				"expression": "taunt",
				"subtitle": "哟，解球解成犯规啦？我就说我这斯诺克够绝吧，哈哈哈哈！",
			},
			{
				"id": "t4_opp_pot_1",
				"event": "player_great",
				"expression": "tilted",
				"subtitle": "嚯！这紧袋你都能扎进去？小伙子有点手艺啊，大爷差点把茶喷出来！",
			},
			{
				"id": "t4_opp_pot_2",
				"event": "player_great",
				"expression": "tilted",
				"subtitle": "好家伙，连顺逆毛都被你摸透了？现在年轻人真不讲武德！",
			},
			{
				"id": "t4_win",
				"event": "win_ai",
				"expression": "smug",
				"subtitle": "承让承让！回去把基本功练扎实咯，大爷在这儿沏好茶等你再来交学费！",
			},
			{
				"id": "t4_lose",
				"event": "win_player",
				"expression": "rage",
				"subtitle": "哎哟喂，居然翻车了？！真服了你们这帮年轻人，不行，大爷不服，再来一盘！",
			},
		],
	},
	"tour_5_masters_final": {
		"id": "tour_5_luting",
		"station_id": "tour_5_masters_final",
		"display_name": "陆霆",
		"short_name": "陆霆",
		"title": "清台终结者",
		"has_live_portrait": true,
		"portrait_dir": "res://assets/textures/portraits/tour_5_luting/",
		"depth_map_path": "res://assets/textures/portraits/tour_5_luting/depth.png",
		"expressions": ["idle", "taunt", "smug", "focus", "tilted", "rage"],
		"accent_color": Color(1.0, 0.34, 0.30),
		"eye_center_uv": Vector2(0.54, 0.385),
		"voice_dir": "res://assets/audio/voice/opponents/tour_5_luting/",
		"archetype_tags": ["职业球王", "一杆清台"],
		"quote": "站上决赛台，只许漏一次，就能结束整局。",
		"stats": {
			"accuracy": 97,
			"offense": 94,
			"position": 96,
			"defense": 88,
		},
		"ai_style": {
			"aggression": 0.84,
			"power_bias": 1.02,
			"safety_threshold": 0.48,
			"shape_weight": 1.35,
			"snooker_weight": 1.20,
			"bank_combo_weight": 1.35,
			"side_pocket_bonus": 1.05,
			"long_pot_bonus": 1.15,
		},
		"voice_lines": [
			{
				"id": "t5_start_1",
				"event": "start",
				"expression": "taunt",
				"subtitle": "能一路踢馆站上总决赛，你确实不简单。但在这张禁俯视的球台上，漏一次球就结束了。",
			},
			{
				"id": "t5_start_2",
				"event": "start",
				"expression": "taunt",
				"subtitle": "八十一毫米紧袋，真实顺逆毛绒呢，没有上帝视角。深呼吸，开始决战吧。",
			},
			{
				"id": "t5_taunt_1",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "回答我，看这么久，你是在算走位，还是在害怕失误？出杆吧！",
			},
			{
				"id": "t5_taunt_2",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "决赛的聚光灯下，犹豫就会败北。拿出你通关前四站的胆量来。",
			},
			{
				"id": "t5_taunt_3",
				"event": "idle_taunt",
				"expression": "taunt",
				"subtitle": "汗流浃背了吗？不用紧张，反正你出完这杆，台面就归我了。",
			},
			{
				"id": "t5_turn_1",
				"event": "ai_turn",
				"expression": "focus",
				"subtitle": "机会已到。别眨眼，接下来由我接管清台节奏。",
			},
			{
				"id": "t5_turn_2",
				"event": "ai_turn",
				"expression": "taunt",
				"subtitle": "你漏了一丝破绽。职业赛场上，这一丝破绽就足以终结比赛。",
			},
			{
				"id": "t5_pot_1",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "干脆利落！在绝对的准度面前，紧袋口形同虚设。",
			},
			{
				"id": "t5_pot_2",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "连杆推进！感受到了吗，这就是大师总决赛的压迫感！",
			},
			{
				"id": "t5_pot_3",
				"event": "ai_pot",
				"expression": "smug",
				"subtitle": "完美叫位！离清台只剩最后一步，你还能坐得住吗？",
			},
			{
				"id": "t5_miss_1",
				"event": "ai_miss",
				"expression": "rage",
				"subtitle": "什么？！这颗球居然擦角弹出！可恶，顺逆毛力道多了一丝！",
			},
			{
				"id": "t5_miss_2",
				"event": "ai_miss",
				"expression": "rage",
				"subtitle": "该死！居然在关键球上失手了，绝不原谅自己的低级失误！",
			},
			{
				"id": "t5_miss_3",
				"event": "ai_miss",
				"expression": "tilted",
				"subtitle": "失算了，低估了这道绒呢的阻力。球权归你，让我看看你敢不敢清。",
			},
			{
				"id": "t5_foul_1",
				"event": "player_foul",
				"expression": "smug",
				"subtitle": "犯规送自由球？谢谢，这局你可以提前准备下一盘了。",
			},
			{
				"id": "t5_foul_2",
				"event": "player_foul",
				"expression": "taunt",
				"subtitle": "压力之下手变形了吗？决赛场不相信眼泪，自由球我收下了。",
			},
			{
				"id": "t5_opp_pot_1",
				"event": "player_great",
				"expression": "tilted",
				"subtitle": "哼，居然顶着压迫打进这种神仙球？看来我小瞧你了。",
			},
			{
				"id": "t5_opp_pot_2",
				"event": "player_great",
				"expression": "tilted",
				"subtitle": "有意思，能把我逼出真本事的挑战者，今年你是第一个！",
			},
			{
				"id": "t5_win",
				"event": "win_ai",
				"expression": "smug",
				"subtitle": "总决赛落幕！冠军王座依旧属于我，想抢走它，拿出更强的杆法再来吧！",
			},
			{
				"id": "t5_lose",
				"event": "win_player",
				"expression": "rage",
				"subtitle": "不可思议！我居然在总决赛台被你挑落马下……我承认刚才说话太大声了，新科球王，敬你一杆！",
			},
		],
	},
}


static func has_opponent_for_station(station_id: String) -> bool:
	return OPPONENTS_BY_STATION.has(station_id)


static func get_opponent_for_station(station_id: String) -> Dictionary:
	if not OPPONENTS_BY_STATION.has(station_id):
		return {}
	return (OPPONENTS_BY_STATION[station_id] as Dictionary).duplicate(true)


static func get_opponent_by_id(opponent_id: String) -> Dictionary:
	if opponent_id.is_empty():
		return {}
	for st_id in OPPONENTS_BY_STATION.keys():
		var profile: Dictionary = OPPONENTS_BY_STATION[st_id]
		if str(profile.get("id", "")) == opponent_id:
			return profile.duplicate(true)
	return {}


static func get_all_opponents() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for st_id in OPPONENTS_BY_STATION.keys():
		out.append((OPPONENTS_BY_STATION[st_id] as Dictionary).duplicate(true))
	return out


static func get_ai_style_for_station(station_id: String) -> Dictionary:
	if not OPPONENTS_BY_STATION.has(station_id):
		return {}
	var profile: Dictionary = OPPONENTS_BY_STATION[station_id]
	var style_var: Variant = profile.get("ai_style", {})
	if style_var is Dictionary:
		return (style_var as Dictionary).duplicate(true)
	return {}


static func get_ai_style_by_id(opponent_id: String) -> Dictionary:
	if opponent_id.is_empty():
		return {}
	for st_id in OPPONENTS_BY_STATION.keys():
		var profile: Dictionary = OPPONENTS_BY_STATION[st_id]
		if str(profile.get("id", "")) == opponent_id:
			var style_var: Variant = profile.get("ai_style", {})
			if style_var is Dictionary:
				return (style_var as Dictionary).duplicate(true)
			return {}
	return {}


static func get_voice_lines_for_event(opponent_id: String, event_name: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if opponent_id.is_empty() or event_name.is_empty():
		return out
	var profile := get_opponent_by_id(opponent_id)
	if profile.is_empty():
		return out
	var lines: Array = profile.get("voice_lines", [])
	for line_var in lines:
		if line_var is Dictionary:
			var line := line_var as Dictionary
			if str(line.get("event", "")) == event_name:
				out.append(line.duplicate(true))
	return out


static func get_voice_line_info(opponent_id: String, clip_id: String) -> Dictionary:
	if opponent_id.is_empty() or clip_id.is_empty():
		return {}
	var profile := get_opponent_by_id(opponent_id)
	if profile.is_empty():
		return {}
	var lines: Array = profile.get("voice_lines", [])
	for line_var in lines:
		if line_var is Dictionary:
			var line := line_var as Dictionary
			if str(line.get("id", "")) == clip_id:
				var info := line.duplicate(true)
				info["opponent_id"] = opponent_id
				return info
	return {}


static func get_expression_texture_path(opponent_id: String, expr: String) -> String:
	var profile := get_opponent_by_id(opponent_id)
	if profile.is_empty():
		return ""
	var pdir := str(profile.get("portrait_dir", ""))
	if pdir.is_empty():
		return ""
	var exprs: Array = profile.get("expressions", [])
	var chosen := expr.to_lower()
	if chosen.is_empty() or not exprs.has(chosen):
		chosen = str(exprs[0]) if not exprs.is_empty() else "idle"
	if not pdir.ends_with("/"):
		pdir += "/"
	return pdir + chosen + ".png"


static func get_all_ui_strings() -> Array[String]:
	var out: Array[String] = []
	for st_id in OPPONENTS_BY_STATION.keys():
		var profile: Dictionary = OPPONENTS_BY_STATION[st_id]
		for k in ["display_name", "short_name", "title", "quote"]:
			var s := str(profile.get(k, ""))
			if not s.is_empty():
				out.append(s)
		var tags: Array = profile.get("archetype_tags", [])
		for tag_var in tags:
			var ts := str(tag_var)
			if not ts.is_empty():
				out.append(ts)
		var lines: Array = profile.get("voice_lines", [])
		for line_var in lines:
			if line_var is Dictionary:
				var sub := str((line_var as Dictionary).get("subtitle", ""))
				if not sub.is_empty():
					out.append(sub)
	return out
