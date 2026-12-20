-- burner.luau: game side of the iFruit "Burner" app, a street dealing side job.
--
-- Install: copy this file and the "burner" folder into VISE's scripts/ folder.
-- Keep the file name: the phone app reads scripts/.data/burner.json.
-- Needs the npc_director and world_nav libraries that ship with VISE (scripts/lib).
--
-- How it plays
--   * "Load bag" moves the drugs out of the stash bag you carry (on you, beside
--     you, or in the car you last drove) into this mod's street stock.
--   * Open for business and clients text you orders, or post up and they walk up.
--   * You meet them in person: sell, push the price, size them up or walk away.
--     Some pay, some lowball or short you, some rob you, some are undercover.
--   * Stock, clients, heat and reputation are kept inside each story save.

local MENU_ID = "burner"
local SAVE_NAME = "iFruit Burner"

-- ========================================================================
-- Settings you can change
-- ========================================================================
local PLUG_ENABLED = true -- lets you buy stock from the plug in the app
local PLUG_PRICE = 0.75 -- share of the street price the plug charges
local PLUG_AMOUNT = 5 -- units per purchase
local ORDER_WAIT_S = { 25, 70 } -- seconds between texted orders while open
local WALKUP_WAIT_S = { 15, 40 } -- seconds between walk-ups while posted up
local MEET_DISTANCE_M = { 90, 650 } -- how far away a meeting can be
local GAME_PROMPTS = true -- the deal choices as the game's own prompts; false draws Burner's own menu
local MIX_CHANCE = 0.4 -- how often somebody wants more than one kind, when you have them
local STRANGER_CHANCE = 0.35 -- how often a text comes from an unknown number
-- How often each kind of client turns up, before heat, trust and level.
local CHANCES = { good = 58, cheap = 16, short = 9, robber = 10, cop = 7 }

-- price: one street unit. items: game item hash, street units in one of them,
-- and what one is worth in the bag. Street sales come to about 1.5 times that.
local PRODUCTS = {
    { id = "coke", name = "Cocaine", price = 80, items = { { 0xE60D02F5, 8, 400 }, { 0xD298FD10, 6, 300 }, { 0xC4068DE5, 4, 200 } } },
    { id = "ecst", name = "Ecstasy", price = 50, items = { { 0xED5FEE9F, 10, 325 } } },
    { id = "crys", name = "Crystal", price = 75, items = { { 0x446B2FFD, 6, 275 } } },
    { id = "pill", name = "Pills", price = 40, items = { { 0x8F9D8CFA, 10, 260 } } },
    { id = "roid", name = "Anabolics", price = 70, items = { { 0xB86E6A13, 5, 225 } } },
    { id = "acid", name = "Acid", price = 30, items = { { 0x1447376B, 10, 190 } } },
    { id = "weed", name = "Weed", price = 30, items = { { 0xBEFB879F, 8, 150 } } },
    { id = "shrm", name = "Shrooms", price = 40, items = { { 0x849EFA14, 6, 150 } } },
    { id = "vape", name = "Vape oil", price = 40, items = { { 0xB09043FB, 3, 75 } } },
    { id = "lean", name = "Purple drank", price = 40, items = { { 0x2344AD8C, 2, 50 } } },
    { id = "moly", name = "Molly", price = 30, items = { { 0xF7E34C21, 1, 20 } } },
}
local LEVELS = {
    { 0, "Nobody" }, { 300, "Corner regular" }, { 900, "Known face" },
    { 2200, "Connected" }, { 5000, "Heavy" }, { 10000, "Kingpin" },
}

-- Named clients: what they like and who turns up.
local CLIENTS = {
    { "Dex", { "weed", "vape", "acid" }, "a_m_y_aa_skatewear_casual_mixed_mid_00" },
    { "Marisol", { "ecst", "moly", "coke" }, "a_f_x_aa_hiphop_nightlife_mixed_mid_00" },
    { "Tug", { "roid", "pill" }, "a_m_x_aa_genpopfitness_sport_mixed_mid_00" },
    { "Skeeter", { "crys", "pill" }, "a_m_x_aa_tweaker_mixed_mixed_low_00" },
    { "Bex", { "shrm", "weed", "acid" }, "a_f_x_aa_newager_mixed_mixed_mid_00" },
    { "Lonnie", { "lean", "pill", "weed" }, "a_m_y_aa_hiphop_casual_mixed_mid_00" },
    { "Raver Kat", { "ecst", "moly", "acid" }, "a_f_x_aa_promotergirl_nightlife_mixed_mid_00" },
    { "Old Gil", { "weed", "pill" }, "a_m_o_aa_genpopretireecasual_mixed_mixed_mid_00" },
    { "Coach", { "roid", "pill" }, "a_m_x_aa_sportsfan_casual_mixed_mid_00" },
    { "Yuli", { "coke", "ecst" }, "a_f_x_aa_shopping_mixed_mixed_high_00" },
    { "Manny V", { "coke", "lean" }, "a_m_y_aa_streetwear_casual_mixed_mid_00" },
    { "Professor", { "acid", "shrm" }, "a_m_x_aa_entrepreneurbohemian_casual_mixed_mid_00" },
    { "Duchess", { "coke", "pill" }, "a_f_o_aa_plasticsurgery_mixed_mixed_high_00" },
    { "Kit", { "lean", "vape", "moly" }, "a_m_y_aa_hypebeast_casual_mixed_high_00" },
    { "Wavy", { "ecst", "coke", "shrm" }, "a_m_y_aa_nightclubpromoter_mixed_mixed_mid_00" },
    { "Broker Bill", { "coke", "crys" }, "a_m_m_aa_corporate_formal_mixed_high_00" },
}
local WALKUP_MODELS = {
    "a_m_x_aa_genpop_casual_mixed_mid_00", "a_f_x_aa_genpop_casual_mixed_mid_00",
    "a_m_x_aa_junkie_mixed_mixed_low_00", "a_f_x_aa_junkie_mixed_mixed_low_00",
    "a_m_y_aa_tourist_casual_mixed_mid_00", "a_f_x_aa_tourist_casual_mixed_low_00",
    "a_m_y_aa_criminalinnercity_casual_mixed_low_00", "a_f_x_aa_criminalcity_mixed_mixed_mid_00",
    "a_m_x_aa_hiphop_casual_mixed_mid_00", "a_f_x_aa_hiphop_casual_mixed_mid_00",
}

-- Bags the player can carry. Contents are in the bag's own inventory.
local BAG_MODELS = {
    "duffle_01a", "duffle_01b", "duffle_tools_01a", "duffle_tools_01b", "duffle_weapon_01a", "heist_01a",
    "rucksack_01a", "rucksack_03a", "rucksack_gym_01a", "rucksack_food_01a", "tote_01a", "tote_classy_01a",
    "store_01a", "store_01b", "store_01c", "shopping_01a", "grocery_01a", "dodo_01a", "dwnply_01a",
    "airport_real_01a", "handbag_02a", "maguffin_01a", "scuba_01a", "fish_cooler_01a",
}

-- ========================================================================
-- What people say. %d is the amount, %s the product or place.
-- ========================================================================
local LINES = {
    order = {
        "You around? Need %d %s.",
        "Yo. %d %s, same as always.",
        "Can you do %d %s?",
        "Friend said you're good. %d %s?",
        "Got cash on me. %d %s please.",
    },
    order_cop = {
        "Hello. I would like to purchase %d %s from you.",
        "Looking for %d %s. Money is no problem.",
        "Need %d %s today. Come alone.",
        "You sell %s right? I'll take %d.",
    },
    order_robber = {
        "Need %d %s. I'll pay extra, just be quick.",
        "%d %s. Come round the back, not the front.",
        "Bring %d %s. You driving or on foot?",
    },
    order_cheap = {
        "%d %s but I'm a bit tight this week.",
        "Do me a deal on %d %s?",
        "What's your best price on %d %s? Be nice.",
    },
    hello = { "That you? Let's do it.", "Finally. You got it?", "Quick, before somebody looks.", "Hey. Right on time." },
    hello_cheap = { "So about the price...", "I only brought this much, honest.", "Other guy does it cheaper, you know." },
    hello_robber = { "You alone?", "Show me the stuff first.", "Nice car. That yours?" },
    hello_cop = { "Hi. You have the product?", "So just to be clear, you are selling this to me?", "Great. How much do you have in total?" },
    raise_yes = { "Fine. But that's it.", "Damn. Okay, okay.", "You're killing me. Deal." },
    raise_shady = { "Yeah, sure, whatever you want.", "Fine, fine. Any price. Let's see it." },
    raise_no = { "No chance. Take it or leave it.", "I said what I said.", "That's all I got." },
    raise_leave = { "Forget it, man. I'm out.", "Greedy. Lose my number." },
    paid = { "Pleasure. I'll text you.", "You're a lifesaver.", "Good stuff. Later.", "We never met." },
    size_good = { "Fidgety, but the money's real.", "Looks harmless. Just wants to get home." },
    size_cheap = { "More cash in the other pocket. He can pay more." },
    size_short = { "The roll of cash is folded odd. Count it before you hand over." },
    size_robber = { "One hand never leaves the pocket. Keeps checking the street." },
    size_cop = { "Clean shoes, new burner, and something taped under the shirt." },
    size_none = { "Can't get a read." },
    short_caught = { "Alright, alright! Here's the rest." },
    short = { "You count it after they leave. It's short." },
    rob = { "Hand it over. All of it. Now.", "Change of plan. Give me the bag.", "Don't be stupid. Drop it." },
    rob_backs_off = { "Whoa, okay! Crazy! I'm gone!", "Not worth it, man!" },
    snatch = { "Thanks, sucker!", "Too slow!" },
    cop = { "Police! Don't move!", "VCPD! Hands where I can see them!" },
    wanted = { "You brought cops?! I'm out!", "Sirens? No way. Bye." },
    walk = { "Seriously? Waste of my time.", "Whatever. Your loss." },
}

-- Meeting spots: x,y,z,name label. From github.com/shyncf-source/gta6-runtime-hashes.
local SPOTS = "-2223,-3188,11,31211E9A;-6362,3532,8,FFB926CB;-6593,289,9,15E14F9B;21,165,3,DB047B4E;-206,4015,6,ABDDF5DC;-418,866,3,6F58710E;-302,163,8,0560EC1B;-1980,157,3,E265A47D;-2839,763,4,6A4CC90A;-5229,3530,65,094D83BF;-4389,229,11,4C732090;-4240,7197,66,35A7DCBA;-1382,6444,39,EBC89332;-1328,512,3,AA9256B4;-619,4853,24,0132EB03;-1,4218,5,7CE8F9D7;-2800,4370,23,22A6E5A1;-6331,3292,6,9DA91DEA;-2786,736,4,B2F0C63C;2046,-263,5,C4C3656A;-4833,1894,12,D573904F;-4832,-3357,3,03B9C146;-3772,4908,18,70FBD625;-2959,-3255,10,E12D0F68;-2749,784,4,04DDDF2C;-2827,741,4,268E18F5;-6379,3588,8,509C7FDF;-778,475,4,FAF10E3F;-4766,2481,17,A8A66062;-2799,690,4,83F6559B;257,550,7,563DA9C4;-775,-573,3,594426CA;1734,549,3,44A76170;-26,71,3,5222E881;-6808,197,14,535D1894;-281,171,3,482CF592;1721,188,4,EAA6DA44;-1251,-1623,8,DCCE557D;1676,1322,3,A6E0BFB7;-1212,694,4,155ACC78;-2596,-3180,11,9206C039;1788,477,4,E803B343;-1227,218,1,937A8F65;-6861,146,12,CC0AC697;-6976,276,14,217F8B1A;1669,-1651,4,B2A427AB;-4098,2808,10,6A65C8FA;-1375,799,4,4BF307AF;-2876,773,4,37AD04E1;-1296,410,2,FF628F3D;-812,-244,3,78744379;-2651,-4659,3,9F922489;-270,1108,3,CD9A26DA;-721,-205,3,2FAD8CA2;-529,-448,4,600E0C10;1683,1344,3,A33152B7;-937,-987,3,AC0EB327;1707,1120,4,D91405EA;-2733,4390,28,6C8A9AD5;-4486,109,11,2A51293D;-4135,1009,5,1D44AAA5;-2667,-4725,3,E88DA75D;-340,3750,9,480B6CEB;-1039,1590,5,00CAB041;-3198,4263,31,DE4FB19F;-4872,-3430,7,3A5131FC;-2823,-3421,4,D55BACCD;-274,282,7,5CD74F39;-2320,159,4,D4764CC9;-250,1783,3,A6D60F50;1649,1340,3,D821EAF5;-841,-61,3,91C89F28;-361,-154,3,D26578FC;-4194,2653,8,0B21663A;-3553,-2989,2,B0DB3705;-2179,-5749,5,143A7AA8;-1604,-1948,4,35C24D2F;-1423,-1456,3,F472B57B;267,507,4,91837C54;1704,1244,5,4957A06D;-387,324,3,BA460858;-254,1828,3,2D6A1FB6;1877,854,4,1C5D5755;-381,1537,3,BD00B6D8;-498,688,4,C4C68ABA;-6882,183,17,FEAA72B4;-6405,2781,11,80AB3A7B;-2662,-6096,4,8BF1E0DE;-5918,0,6,7DA64059;-7389,2202,5,FE3961F6;1731,-145,4,FD706141;-181,4048,7,59907ECE;-6934,369,12,B9696E72;-253,2212,3,9717E189;1585,1310,3,E9E04003;1858,689,5,A157BE14;-1210,-1217,4,E94367CE;-335,1735,3,CC31DDA4;-5558,-1454,40,00BE4C69;-6574,3760,7,8AB42149;1497,856,5,863D1E71;-1321,2895,11,2187C7D1;1416,1259,3,BB849F23;1734,1049,5,047C65A0;-5195,-3238,4,3EAA3FD5;44,-1659,7,F4560E6F;-2028,-5645,4,BD4D04B3;-854,88,3,C5540659;1500,1346,4,4CFF1EEA;1503,346,4,4CFF1EEA;-3882,706,4,CC06388D;-2032,1147,6,34AC0D68;-56,1934,3,AB510062;-1985,198,3,290B13EF;-596,1886,3,6F238BCF;-1705,-2177,6,AD1F8B5C;-3272,-2961,9,9D630954;1550,1263,3,1DF1C1EA;-17,98,3,9E218075;-6865,544,2,52407F53;-798,2942,8,779F8D42;-4931,-3427,1,7F6F79AD;-1221,-1812,4,89319FD0;-1162,-1192,3,0EC3D8A4;-223,-71,3,38971A44;1548,-183,4,97470E64;-3087,4308,26,3F25A897;-283,94,4,08891D21;-4412,241,11,1A6EE210;-2275,-3469,8,9F9D5CCD;-3586,-2911,3,0752DC8A;-5145,-3186,4,63149819;-2589,-3051,11,9B4C698D;-2660,4159,24,59E0DB98;-6536,-184,8,1BBCB6F3;1917,-500,5,1C76F73B;-205,3976,6,35998955;-6798,372,10,039255CF;-345,2086,3,420D80EE;-899,-1087,8,3BC24496;-181,4007,6,4464A6EB;-204,-86,8,A644F59E;1630,303,3,818A8FB6;1822,1349,4,7DC408C9;1922,-175,2,AC47FDC5;-1265,-1654,8,DF99360C;421,-1959,6,4833FB7D;-6892,273,18,044C3C63;-244,2176,3,13C92460;1753,-144,4,15A46DC3;-1303,-1634,8,403E50E9;-6830,256,12,F3FF6219;-300,2299,4,7EB6A348;-1778,-82,3,E5E040A8;-1373,2876,11,91475D35;-161,-67,4,4B799833;-1656,-2370,6,3AB1FF72;-1506,-597,3,B6A807F3;-601,680,3,8CC0951B;-6335,3494,7,F836F261;-1625,-494,4,C6160D96;-217,-40,4,3A127545;-2349,-3265,12,69F05D99;1641,276,4,B11F8471;-1090,721,5,C9790135;-2879,825,4,ED04A63A;-897,98,3,077428A0;-340,232,3,F01BC191;-5224,-3453,5,2F3FC0D5;2018,-71,3,FF37176B;-269,-49,3,8A812FB9;-4774,4433,15,6A4C2D08;2134,-35,3,BDB2B6BE;-1246,1186,5,0993B464;-1182,11,1,C4CF404B;-938,1553,4,BC93F723;-1062,144,3,599E0938;-2756,-3364,6,863E76C7;-6856,293,13,1F7B4C0C;-3327,2910,10,549FC059;1168,-1505,2,FE69E330;-2812,-6320,5,9B54F95A;-2594,-3286,10,54B90294;-332,2316,3,C90CB7F3;-296,1797,3,1C657C50;-3573,-2825,4,084ED23E;1988,-88,3,D30D554D;-990,-1020,3,90877E69;-302,117,8,14D08AFA;-1066,-1241,3,69F52D9E;-6701,-117,8,1D31F93E;-1274,2518,11,6039C5EC;-5248,3513,65,4CB2501F;-547,52,3,A829A502;-4282,-336,12,29D41200;-4078,-2519,20,414C3872;-3292,1457,5,C5C1CFCF;-1305,-1612,9,34377454;-6409,367,8,8601666B;-1170,222,2,49850E10;-2072,-2109,4,A50A3046;-6960,461,8,1A4EC97E;-501,-205,3,EB43741F;1755,750,3,CCE9677D;-1092,-1382,4,9899469B;1819,66,11,A54820EA;-3870,4975,18,9C38A86B;707,-1790,7,7E1207EA;-1279,-1628,5,36F096C2;-1220,-120,2,A2D09CEB;-361,1729,3,4CBE5B97;-974,1562,4,263E2AAE;2084,1373,6,F84F55DF;2009,1785,8,44F0833E;2061,1608,5,4A355801;-475,-209,3,1B98EEE1;-2259,-5265,4,E6CF5278;1794,-490,3,3CAD7CB8;-519,-142,3,5F55D97F;1577,2597,3,0AB28635;1992,1584,4,06004F98;-691,1224,4,1E936593;1937,-268,13,0D9CF71C;-2752,695,4,D08FC69E;-162,618,3,64FCCFB8;-684,479,4,1285EC9D;-4989,-3596,3,AE8B9ADD;1940,490,6,6EC7A41E;-832,-1424,6,ECF905F1;-6322,-6534,3,CC840DFC;-2901,-6386,4,CC840DFC;2000,1159,6,13A1AA39;-3351,5342,45,2F79CEB6;-658,-822,5,CD5729CB;-7239,155,6,A12369CF;1574,2483,4,A9E96B59;2083,1121,6,1A0BDEFE;754,2343,8,95E3C5A7;1641,2382,4,94CF4125;-211,426,11,B2C82BF7;-4092,-3088,6,277938C4;1163,998,6,9249B6F6;1203,840,7,6E3AFEA0;2094,1041,4,0C2A85B8;-387,-1254,6,F5041770;1961,1856,6,5B07AF6C;-7116,6,7,9E283742;1738,1833,3,3444E5DA;1820,1591,6,A50CDD12;-7096,110,8,03DD8613;1948,2025,2,94F901CC;1950,635,4,A6113B2A;2015,28,4,E04DF1AC;1833,2094,6,16BE747B;466,213,3,88C0D82A;586,-2105,4,AFECF08B;106,583,3,480D6074;1671,1861,4,1E9AE0C9;-1071,-1317,4,4D879D99;-1296,-1940,11,2593E8DB;-1176,-1732,4,5C947BDC;-942,1304,4,1D83E7B5;-1978,-2004,5,BC58C561;-2772,688,4,84B39EE9;-2835,564,4,FB988362;-353,44,3,0B0832E4;-2543,-3443,10,2377AA5F;1966,1081,7,16829D42;-3303,-6588,11,A3A6E7C7;2124,316,8,4FED42EA;-1901,-5500,3,A57A8E77;-2604,-3890,3,697FAC4F;2085,1152,6,EED59399;-2530,-5716,3,6F6105F6;-1884,7996,3,ED0F8A63;-2741,-6411,6,182B7E58;-2472,-5650,3,182B7E58;-4489,224,13,C95F709A;-3357,2798,13,B8A9561F;-2016,-5346,7,D3A8A0AE;-4049,7184,66,AA2B4933;-1592,-666,3,81C5940C;-321,4232,6,A9966550;-781,2838,8,8F0B7B84;-24,2220,2,65D3F508;-2361,-3481,7,D8EB98B7;-985,1599,4,703C5556;-6343,3517,9,4E0AC656;-6331,2775,11,416906E5;-5766,6620,16,E5684FA7;-756,670,5,3AE6E36C;-4827,-3393,2,ABC6D5AF;1625,133,3,30CE78E8;-6548,3122,2,C1A1B68D;-75,1937,4,7F8078D5;-2759,917,5,87A59AB5;-2059,1134,7,D7808F62;-1696,-1755,6,CE97CF8F;-1057,204,4,86D0668B;-1980,177,3,1126D213;1647,1745,5,8EC35AFD;-882,884,4,2FB322A6;-6384,-6400,5,3F29AE8C;-1296,1004,4,3F29AE8C;-708,1150,3,3F29AE8C;159,4041,4,1BBE2197;-1421,2523,14,19BA6D91;-6230,-761,8,17910A77;-647,1914,4,9D1ACCC2;-1672,-2190,5,9D3E227C;-3634,751,3,9AC9035D;-3560,834,7,8909DFDF;-1303,986,3,2340C15D;-1568,-76,3,C7A7D91B;-1082,-898,3,814F47AF;939,2909,7,4320775C;-3987,2123,7,6D8766A4;-1354,803,5,A3FD5742;-3224,4262,30,E84C867E;-2476,-5972,5,A6BC8C2F;1729,1015,6,C36B9E22;-1988,-2161,6,ADA38D42;-662,1218,4,CBCF59DD;-1300,-403,4,66766CDB;1677,392,4,7927FC97;-3083,-6527,5,7CE0AADE;1776,1392,3,03040242;-1070,1265,6,74B5F13B;-399,1262,4,D51CEFAA;-6374,3861,18,6F11C9D9;-820,-973,2,75489175;-2314,3809,26,C121CF0B;-753,1783,5,D8D1E843;-6190,4528,16,04CEDA3C;-1993,-5336,7,BC291D78;-288,2235,4,0179139D;-1222,2896,11,FAE7A256;1770,1021,5,76EC4459;-1216,-1715,4,CBAC4A98;-1760,-2209,5,E88CE2B2;-777,901,4,2D638F9A;-1658,-2078,6,E5454BEE;-2546,-3624,10,21D99007;-669,1174,4,FFE1C6CE;-1125,1324,6,F95106E5;-1252,642,4,B489BB73;-1453,-590,4,77F44C32;-629,1657,6,3F25767F;1891,1601,5,3BA85269;1418,1747,14,AF3BC026;-367,1510,4,A5D2A9D0;2016,404,3,80ED86D1;1600,368,5,91C6153B;-821,-564,4,005ECB09;1798,966,4,8C787910;-2744,4365,24,A24EED7F;-750,939,3,D593DC9E;-800,-298,3,30788FF5;-385,1842,3,2EF99CD1;-6396,3626,8,392038C4;-1372,403,2,0D0374EF;-1185,1130,5,E6EA2DA1;-2097,-5489,13,07D34097;-1054,1394,5,524FDB02;-304,93,4,BECB39D8;-250,1958,4,F780CAA4;-6633,-134,7,A12C7E4E;-1770,-2504,6,6376511E;-2792,4568,24,B2660DD9;-2849,696,4,A4A8DED3;-700,1193,4,F3CCA870;-2178,-5768,12,BE78EE15;1845,1312,7,FC09488A;-1212,17,8,5FE498BA;-2388,-5858,9,198039BD;-1281,-808,4,40133175;-308,-6,3,EC515C51;-3178,-6659,4,A392952E;1939,1156,5,9864A5FC;-565,-65,3,01B23334;-317,243,8,D3B919D6;-6361,3890,18,8805A4D0;-6292,4227,24,668B6175;-6408,2615,17,B141812B;1807,505,5,0213E27A;-6250,-690,11,32799967;-310,32,3,2CD14432;-2780,787,4,A12E9333;-322,154,8,B1015C40;-2942,-6400,6,380B7111;1845,1349,10,9263F619;-420,1621,5,59124834;-1798,2702,19,E60A0B3D;-3380,2821,12,45BB24F9;-1426,6359,99,02AC6134;1801,311,5,6B1D9C99;-1793,-2463,6,048935D2;-6423,-6346,3,66AA5B2A;-3298,4243,32,0A963C4A;-1718,426,4,249CCB7F;1675,1370,4,E3BD1FF0;-1365,-597,4,1AE9B45B;-1204,-1750,4,48627A12;-2777,4335,24,8804B508;-2577,-3552,11,32DF8A88;-6366,2774,11,77DC764B;-3205,-6681,8,FD2D6D37;-2324,-3397,10,89308092;-2578,1372,9,0E43D9B9;-1019,1429,5,69AA2FF2;-2613,-3592,10,3C48A423;-2279,-5543,3,903454C4;-6529,2959,5,D7118077;-2427,-5886,8,E9197B4F;-1835,374,4,D8E7CB0B;-6536,3609,6,2ED3E69D;-384,1808,3,C7E86A75;-1009,1490,5,5DBF59AB;-6344,2744,13,69FDDB54;1846,600,4,DB91749F;-6747,4041,4,55A97D21;-6934,182,16,4661319F;-2143,-5533,6,BDCB784E;-4005,5721,90,D62EC2CE;-5282,3577,65,B1B87B00;-1283,803,6,2E364EAA;1945,1315,4,EB2DFF92;-154,4028,6,D494779F;1780,1349,4,A54F2E44;-2553,-3368,9,802D95A2;-2805,-6301,5,5FF9FCD3;-794,-278,4,440C291E;-1100,1204,6,F2F92FFF;-781,987,4,65689E79;-4098,-2360,27,B36C8845;-622,1918,4,16942E4A;-1271,6341,39,D1C33C01;-5332,1098,58,8C147A96;-1109,-888,3,EC919F83;1800,43,4,16703B0B;-1008,1541,5,AA24DF40;-2683,-6112,6,14D9CAC7;1899,1620,6,FBBF83D9;-6347,3365,7,685C3489;-760,651,4,96111C13;-2767,769,4,AC8494B7;-1304,816,7,A7ECD6D7;-165,2184,6,16E4AB92;-1215,1133,12,B5BEBDA2;-2567,-3402,13,423683F1;-4953,-3356,6,27476E39;-579,-236,3,379019DC;-322,3960,7,D6E83E46;-280,51,3,9D8EF090;-768,-282,3,CF606978;-1756,-2422,10,2FA8A029;-892,-1033,8,BB5262B2;-343,1766,3,1E1B9ED1;-548,-45,6,019F11DC;-1125,6471,32,EF5C3BD1;-2018,2820,22,7D65545F;-2023,3900,35,57DB8C4C;-240,3952,103,E8712BC0;-234,2324,3,4CBB1968;1703,-145,4,A848126F;1733,581,3,256FB94F;-1211,84,1,B86E5F9B;-3764,2955,30,73D254B9;-645,1174,3,547657F9;-1266,-1772,5,76E8AA7A;-6762,-96,9,0F75FD72;-2838,830,4,D4FBABC6;-154,3954,6,D675A6D4;1727,1182,5,8DEEE3CD;1816,1315,4,3AD2838C;-234,4037,86,654E08FC;-6934,326,12,DC29A165;-212,2244,3,5A44B773;1438,1292,3,B6EF722F;1765,635,4,5D59D165;-168,-100,5,D6E5C34F;1732,434,3,02D33CB6;1880,1370,4,F3608310;-184,406,8,882A381B;-280,3963,6,494C50E9;-1738,-2417,10,5DA8564D;1620,214,9,DA93B199;-912,-997,3,2806B5E2;-1186,58,1,1C4D0DC9;1572,1225,4,9B4670BE;1765,906,4,D74CABF5;1576,512,4,26C63C26;-738,888,3,818C93EB;-372,1557,3,6D81D31D;-938,1647,14,25AAC4D7;1843,1201,5,A57376F8;-1239,286,1,AD7AAA33;1447,1316,3,26C8485E;-686,-838,3,E316CB9B;1789,1317,4,9C5DA48D"

-- ========================================================================
-- Small helpers
-- ========================================================================
local function log(text)
    vise.log("burner: " .. text)
end

local libs_ok, NpcDirector = pcall(require, "npc_director")
local nav_ok, WorldNav = pcall(require, "world_nav")
if not libs_ok or not nav_ok then
    log("ERROR: npc_director.luau and world_nav.luau must be in scripts/lib. Reinstall VISE. "
        .. tostring(if libs_ok then WorldNav else NpcDirector))
    return
end

local cast = NpcDirector.Director.new({ default_cleanup_mode = "delete" })
local blips = WorldNav.BlipTracker.new()

local rng_state = math.floor(vise.time.clock() * 1000) % 2147483646 + 1
local function rand()
    rng_state = (rng_state * 48271) % 2147483647
    return rng_state / 2147483647
end
local function between(lo, hi)
    return lo + (hi - lo) * rand()
end
local function pick(list)
    return list[math.min(#list, math.floor(rand() * #list) + 1)]
end
local function chance(p)
    return rand() < p
end

-- Calls a native and returns its first value, or nil when it raised an error.
-- The first error of each native is logged.
local failed = {}
local function ask(native, signature, ...)
    local ok, a = pcall(vise.native.call, native, signature, ...)
    if ok then
        return a
    end
    if not failed[native] then
        failed[native] = true
        log(native .. " failed: " .. tostring(a))
    end
    return nil
end

local product_by_id = {}
for _, p in PRODUCTS do
    product_by_id[p.id] = p
end

-- ========================================================================
-- Progress, kept inside each story save
-- ========================================================================
local function new_state()
    local s = { heat = 0, xp = 0, earned = 0, deals = 0, robbed = 0, busts = 0, stock = {}, counted = {}, clients = {} }
    for i in CLIENTS do
        s.clients[i] = { trust = 20, burned = false, deals = 0 }
    end
    return s
end

local S = new_state()
local save_generation = nil
local loaded_generation = nil

local function encode(s)
    local stock, counted, clients = {}, {}, {}
    for id, n in s.stock do
        if n > 0 then
            table.insert(stock, id .. ":" .. n)
        end
    end
    for key, n in s.counted do
        if n > 0 then
            table.insert(counted, key .. ":" .. n)
        end
    end
    for i, c in s.clients do
        table.insert(clients, string.format("%d:%d:%d:%d", i, math.floor(c.trust), if c.burned then 1 else 0, c.deals))
    end
    return string.format("v1|%d,%d,%d,%d,%d,%d|%s|%s|%s", math.floor(s.heat), s.xp, s.earned, s.deals, s.robbed, s.busts,
        table.concat(stock, ","), table.concat(counted, ","), table.concat(clients, ","))
end

local function decode(text)
    local s = new_state()
    local parts = string.split(text, "|")
    if parts[1] ~= "v1" or #parts < 5 then
        return s
    end
    local n = string.split(parts[2], ",")
    local function num(i, hi)
        return math.clamp(math.floor(tonumber(n[i]) or 0), 0, hi)
    end
    s.heat, s.xp, s.earned = num(1, 100), num(2, 1e9), num(3, 1e12)
    s.deals, s.robbed, s.busts = num(4, 1e9), num(5, 1e9), num(6, 1e9)
    for id, count in string.gmatch(parts[3], "(%a+):(%d+)") do
        if product_by_id[id] then
            s.stock[id] = math.min(tonumber(count) :: number, 1e6)
        end
    end
    for key, count in string.gmatch(parts[4], "([%w_]+):(%d+)") do
        s.counted[key] = tonumber(count)
    end
    for i, trust, burned, deals in string.gmatch(parts[5], "(%d+):(%d+):(%d+):(%d+)") do
        local c = s.clients[tonumber(i)]
        if c then
            c.trust, c.burned, c.deals = math.clamp(tonumber(trust) :: number, 0, 100), burned == "1", tonumber(deals)
        end
    end
    return s
end

local function save()
    if save_generation == nil then
        return false
    end
    local ok, set, why = pcall(vise.gameui.save_set, SAVE_NAME, save_generation, encode(S))
    if not (ok and set == true) then
        log("progress not kept: " .. tostring(if ok then why else set))
        return false
    end
    return true
end

local function level()
    local at = 1
    for i, l in LEVELS do
        if S.xp >= l[1] then
            at = i
        end
    end
    return at
end

local function stock_of(id)
    return S.stock[id] or 0
end

local function add_stock(id, n)
    S.stock[id] = math.max(0, stock_of(id) + n)
end

local function stock_total()
    local n = 0
    for _, count in S.stock do
        n += count
    end
    return n
end

local function add_heat(n)
    S.heat = math.clamp(S.heat + n, 0, 100)
end

-- ========================================================================
-- Messages: a HUD card from a person, and the line at the top of the app
-- ========================================================================
local PICTURE = "burner/burner.png"
local picture_key, picture_tried = nil, false
local message, message_id = "", 0
local shown = 0 -- how many HUD notices were shown, see poll_command

local function say(text)
    message = text
    message_id += 1
end

local function card(who, text)
    shown += 1
    if type(vise.gameui) ~= "table" or not vise.gameui.available() then
        log(who .. ": " .. text)
        return
    end
    if not picture_tried then
        picture_tried = true
        local ok, key = pcall(vise.gameui.picture_load, PICTURE, "ifruit_burner")
        picture_key = if ok and type(key) == "string" then key else nil
    end
    local ok, id = pcall(vise.gameui.notice, "card", who, text, picture_key, 7)
    if not ok or type(id) ~= "number" then
        pcall(vise.gameui.notice, "tip", "", who .. ": " .. text, nil, 7)
    end
end

-- A short line about what is going on, not spoken by anyone.
local function note(text)
    shown += 1
    say(text)
    if type(vise.gameui) == "table" and vise.gameui.available() then
        pcall(vise.gameui.notice, "tip", "", text, nil, 6)
    end
end

-- ========================================================================
-- Player
-- ========================================================================
local P = { ped = nil, x = 0, y = 0, z = 0, in_car = false, speed = 0, wanted = 0, dead = false, ready = false }

local function read_player()
    P.ready = false
    if not vise.native.available() then
        return
    end
    local ped = ask("PLAYER::PLAYER_PED_ID", "->h")
    if ped == nil or not vise.native.handle_valid(ped) then
        return
    end
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if not ok or type(x) ~= "number" then
        return
    end
    P.ped, P.x, P.y, P.z = ped, x, y, z
    P.in_car = ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) == true
    P.speed = ask("ENTITY::GET_ENTITY_SPEED", "h->f32", ped) or 0
    P.wanted = ask("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped) or 0
    P.dead = ask("ENTITY::IS_ENTITY_DEAD", "h->b", ped) == true
    P.ready = true
end

local function distance(x, y)
    return math.sqrt((P.x - x) ^ 2 + (P.y - y) ^ 2)
end

local function ped_distance(ped)
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
    if not ok or type(x) ~= "number" then
        return nil
    end
    return math.sqrt((P.x - x) ^ 2 + (P.y - y) ^ 2 + (P.z - z) ^ 2)
end

local function ped_gone(ped)
    return ask("ENTITY::DOES_ENTITY_EXIST", "h->b", ped) ~= true
end

local function ped_dead(ped)
    return ask("ENTITY::IS_ENTITY_DEAD", "h->b", ped) == true
end

-- Dead is not the only way to be beaten: fists usually just knock people out.
local DOWN_CHECKS = { "PED::IS_PED_INCAPACITATED", "PED::WAS_PED_KNOCKED_OUT", "PED::IS_PED_FATALLY_INJURED",
    "ENTITY::_IS_ENTITY_FULLY_LOOTED" }

-- Which checks say "down" about somebody who is plainly fine. Those are ignored for them.
local function false_alarms(ped)
    local ignore = {}
    for _, check in DOWN_CHECKS do
        ignore[check] = ask(check, "h->b", ped) == true
    end
    return ignore
end

-- What says that the ped is beaten, or nil.
local function ped_down(ped, ignore)
    if ped_dead(ped) then
        return "dead"
    end
    for _, check in DOWN_CHECKS do
        if not (ignore and ignore[check]) and ask(check, "h->b", ped) == true then
            return check
        end
    end
    return nil
end

local WALLET = 0x96F2DE61
local function cash(delta)
    local balance = ask("VISE::_ADD_CASH", "u32,i64->i64", WALLET, delta)
    return if type(balance) == "number" and balance >= 0 then balance else nil
end

-- Takes money only when there is enough, and gives it back if the sum is off.
local function pay(amount)
    local before = cash(0)
    if before == nil or before < amount then
        return false
    end
    cash(-amount)
    local after = cash(0)
    if after ~= before - amount then
        if after ~= nil and after < before then
            cash(before - after)
        end
        return false
    end
    return true
end

-- ========================================================================
-- The stash bag
-- ========================================================================
-- The drugs are items inside the bag, and the bag is an object with an
-- inventory of its own. So: find bags, ask for their inventory, count items.
-- Reads one of the game's script arrays of entity handles (see VISE's
-- entity-lifecycle notes): count at +0x08, element size at +0x10, from +0x28.
local function read_handles(address)
    local head = if address then vise.memory.read(address, 0x28) else nil
    if head == nil then
        return {}
    end
    local count = buffer.readu32(head, 0x08)
    if count == 0 or count > 64 or buffer.readu32(head, 0x10) ~= 0x10 then
        return {}
    end
    local all = vise.memory.read(address, 0x28 + count * 0x10)
    local out = {}
    if all ~= nil then
        for i = 0, count - 1 do
            local handle = buffer.readstring(all, 0x28 + i * 0x10, 0x10)
            if vise.native.handle_valid(handle) then
                table.insert(out, handle)
            end
        end
    end
    return out
end

local function attached_to(entity)
    local address = ask("ENTITY::_GET_ALL_ATTACHED_ENTITIES", "h->u64", entity)
    if type(address) ~= "string" and type(address) ~= "number" then
        return {}
    end
    local ok, handles = pcall(read_handles, address)
    return if ok then handles else {}
end

local bag_hashes = nil
local function bag_model_hashes()
    if bag_hashes == nil then
        bag_hashes = {}
        for _, name in BAG_MODELS do
            local ok, hash = pcall(vise.mm3_64, "prop_am_con_bag_player_" .. name)
            if ok and hash then
                table.insert(bag_hashes, hash)
            end
        end
    end
    return bag_hashes
end

-- Bags as items, to see in the log whether the game lists one on the player.
local BAG_ITEMS = { 0x65BBF8FB, 0x8C703474, 0x7B719277, 0xAE2777E2, 0x970D49AE, 0x48AF2CEB, 0x352A05E1, 0x5E735873,
    0x0F8B3AA4, 0x1D37D4E9, 0xCAF9B06E, 0xBD1414A3, 0xEAC6F008, 0xDFFCDA74, 0x8F43B903, 0x49128045, 0xF772480A, 0x09B0EC87 }

-- What to count in every inventory: the bags, then every drug.
local COUNTED = {}
for _, hash in BAG_ITEMS do
    table.insert(COUNTED, { hash = hash })
end
for _, p in PRODUCTS do
    for _, item in p.items do
        table.insert(COUNTED, { hash = item[1], units = item[2], worth = item[3], product = p })
    end
end

local function count_item(inventory, hash)
    local n = ask("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID", "i32,u32,b->i64", inventory, hash, true)
    return if type(n) == "number" and n > 0 and n < 100000 then n else 0
end

-- A look through everything that may hold the player's drugs. It takes a few
-- hundred game calls, so in the background it is done a few at a time:
-- advance_scan does up to `budget` steps and returns true once it is finished.
local scanning = nil -- the background look in progress
local bag_object, bag_item = nil, nil -- the bag's object, and its item on the player

local function new_scan()
    return { stage = "worn", at = 1, inv = 1, list = {}, seen = {}, report = {}, object = nil, item = nil,
        found = {}, totals = {}, contents = {}, held = 0, all = 0 }
end

local function add_inventory(scan, id, where, model)
    table.insert(scan.report, string.format("%s%s=%s", where, if model then "(" .. tostring(model) .. ")" else "",
        if type(id) == "number" then string.format("%X", id % 4294967296) else tostring(id)))
    if type(id) == "number" and id ~= 0 and id ~= -1 and not scan.seen[id] then
        scan.seen[id] = true
        table.insert(scan.list, { id = id, where = where })
    end
end

local function add_object(scan, handle, where)
    if type(handle) ~= "string" or not vise.native.handle_valid(handle) or scan.seen[handle] or handle == P.ped then
        return
    end
    scan.seen[handle] = true
    local model = ask("ENTITY::GET_ENTITY_MODEL", "h->u64", handle)
    for _, hash in bag_model_hashes() do
        if string.lower(tostring(model)) == string.lower(tostring(hash)) then
            scan.object = scan.object or handle
        end
    end
    add_inventory(scan, ask("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_OBJECT", "h->i32", handle), where, model)
end

local function scan_worn(scan)
    add_inventory(scan, ask("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", P.ped), "you")
    local worn = attached_to(P.ped)
    table.insert(scan.report, "attached=" .. #worn)
    for _, handle in worn do
        add_object(scan, handle, "worn")
        for _, inner in attached_to(handle) do
            add_object(scan, inner, "worn2")
        end
    end
    add_object(scan, ask("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", P.ped), "carried")
    add_object(scan, ask("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND", "h->h", P.ped), "right")
    add_object(scan, ask("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND", "h->h", P.ped), "left")
    for slot = 0, 3 do
        add_object(scan, ask("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", P.ped, slot), "held" .. slot)
    end
end

local function scan_near(scan, hash)
    local near = ask("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b->h", P.x, P.y, P.z, 3, hash, false, false)
    if type(near) ~= "string" or not vise.native.handle_valid(near) then
        near = ask("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b->h", P.x, P.y, P.z, 3, hash, false, true)
    end
    add_object(scan, near, "bag")
end

local function scan_car(scan)
    local car = ask("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
    if type(car) == "string" and vise.native.handle_valid(car) and not ped_gone(car) and (ped_distance(car) or 99) < 8 then
        add_inventory(scan, ask("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE", "h->i32", car), "car")
        for _, handle in attached_to(car) do
            add_object(scan, handle, "trunk")
        end
    end
end

local function scan_count(scan, inv, what)
    local n = count_item(inv.id, what.hash)
    if n == 0 then
        return
    end
    local key = string.format("%08X", what.hash)
    if what.product == nil then
        table.insert(scan.contents, string.format("%s: bag item %s x%d", inv.where, key, n))
        if inv.where == "you" then
            scan.item = scan.item or { inv = inv.id, hash = what.hash }
        end
        return
    end
    scan.all += n
    scan.held += if inv.where == "car" then 0 else n
    table.insert(scan.found, { inv = inv.id, hash = what.hash, units = what.units, product = what.product.id, count = n, key = key })
    local t = scan.totals[key] or { n = 0, name = what.product.name, worth = what.worth }
    t.n += n
    scan.totals[key] = t
    table.insert(scan.contents, string.format("%s: %s x%d", inv.where, what.product.name, n))
end

local bag = { value = 0, items = 0, held = 0, all = 0, text = "Empty" } -- held: drugs listed outside the car
local last_scan, scans_logged = "", 0
local counted_bag = nil -- the bag S.counted is about, once known

local function finish_scan(scan, verbose)
    -- The game lists a worn bag's contents under the player, so the bag object
    -- itself (inventory A3......) is what tells one bag from the next.
    local bag_id = nil
    for _, inv in scan.list do
        if inv.where ~= "you" and inv.where ~= "car" and bit32.rshift(inv.id % 4294967296, 24) == 0xA3 then
            bag_id = bag_id or inv.id
        end
    end
    if bag_id ~= nil and bag_id ~= counted_bag then
        if counted_bag ~= nil and next(S.counted) ~= nil then
            log("a different bag: nothing in it counted yet")
            S.counted = {}
        end
        counted_bag = bag_id
    end
    bag_object, bag_item = scan.object, scan.item
    -- Logged on request, and by itself whenever something changed.
    local line = table.concat(scan.report, " ") .. " | "
        .. (if #scan.contents > 0 then table.concat(scan.contents, ", ") else "no drugs or bags listed")
    if verbose or (line ~= last_scan and scans_logged < 60) then
        scans_logged += 1
        log("bag scan: " .. line)
    end
    last_scan = line
    local value, items, names, parts = 0, 0, {}, {}
    for key, t in scan.totals do
        local new = math.max(0, t.n - (S.counted[key] or 0))
        value += new * t.worth
        items += new
        names[t.name] = (names[t.name] or 0) + new
    end
    for name, n in names do
        if n > 0 then
            table.insert(parts, name .. " x" .. n)
        end
    end
    table.sort(parts)
    bag = { value = value, items = items, held = scan.held, all = scan.all,
        text = if #parts > 0 then table.concat(parts, ", ") else "Empty" }
end

local function advance_scan(scan, budget, verbose)
    for _ = 1, budget do
        if scan.stage == "worn" then
            scan_worn(scan)
            scan.stage = "near"
        elseif scan.stage == "near" then
            local hash = bag_model_hashes()[scan.at]
            if hash ~= nil then
                scan_near(scan, hash)
                scan.at += 1
            else
                scan_car(scan)
                scan.stage, scan.at = "count", 1
            end
        else
            local inv = scan.list[scan.inv]
            if inv == nil then
                finish_scan(scan, verbose)
                return true
            end
            scan_count(scan, inv, COUNTED[scan.at])
            scan.at += 1
            if scan.at > #COUNTED then
                scan.inv, scan.at = scan.inv + 1, 1
            end
        end
    end
    return false
end

-- A complete look right now, for when the player asks for something.
local function look_in_bag(verbose)
    scanning = nil
    local scan = new_scan()
    if not advance_scan(scan, 100000, verbose) then
        log("bag scan did not finish")
    end
    return scan.found
end

-- Moving drugs out of the bag. The game offers a call that removes an item,
-- and no tested way to take part of a stack, so whole stacks are moved, and only
-- what the bag really lost is credited. When nothing leaves the bag, the stack
-- is credited once and remembered, so loading again cannot copy it.
local loader = nil
local ditch = nil -- getting rid of the whole bag
local cannot_remove = false

local function credit(entry, items)
    local already = math.min(S.counted[entry.key] or 0, items)
    if already > 0 then
        S.counted[entry.key] = (S.counted[entry.key] or 0) - already
    end
    local units = (items - already) * entry.units
    add_stock(entry.product, units)
    loader.units += units
end

-- Asks the game to remove an item (a stack of drugs, or the bag) from an inventory.
local function remove_item(inv, hash, what)
    local guid = ask("INVENTORY::_INVENTORY_FIND_GUID_FROM_ITEMID", "i32,u32->h", inv, hash)
    if type(guid) ~= "string" or not vise.native.handle_valid(guid) then
        log(string.format("remove %s from %X: the game gave no item id", what, inv % 4294967296))
        return false
    end
    local b = buffer.create(16)
    buffer.writestring(b, 0, guid, 16)
    local answer = ask("INVENTORY::_REMOVE_INVENTORY_ITEM_BY_GUID", "i32,buf->i32", inv, b)
    log(string.format("remove %s from %X: answer %s", what, inv % 4294967296, tostring(answer)))
    return answer ~= nil
end

local function start_load()
    if loader ~= nil or ditch ~= nil then
        return
    end
    if save_generation == nil then
        say("Save not ready. Try again")
        return
    end
    local found = look_in_bag(true)
    if #found == 0 then
        say("No drugs found in your bag")
        return
    end
    cannot_remove = false
    loader = { list = found, at = 1, units = 0, waited = 0, asked = false, kept = false }
    say("Moving it out of the bag")
end

local function finish_load()
    local units, kept = loader.units, loader.kept
    loader = nil
    save()
    look_in_bag(false)
    if units > 0 then
        note(string.format("Loaded %d units for the street.", units))
        if kept then
            note("They're still in the bag too. Press Ditch bag in Burner to get rid of it.")
        end
    else
        say("Already loaded. Ditch bag gets rid of it")
    end
end

local function step_load(dt)
    local entry = loader.list[loader.at]
    if entry == nil then
        finish_load()
        return
    elseif entry.count == 0 then
        loader.at += 1
        return
    end
    local now = count_item(entry.inv, entry.hash)
    if now < entry.count then
        credit(entry, entry.count - now)
        entry.count = now
        loader.waited, loader.asked = 0, false
    end
    if entry.count == 0 then
        loader.at += 1
        return
    end
    if not cannot_remove and not loader.asked then
        loader.asked, loader.waited = true, 0
        if not remove_item(entry.inv, entry.hash, entry.key) then
            loader.waited = 99
        end
        return
    end
    loader.waited += dt
    if cannot_remove or loader.waited > 2 then
        if not cannot_remove then
            cannot_remove = true
            log("the game did not take the item out of the bag; counting it instead")
        end
        -- Count this item over every bag at once, so moving a bag changes nothing.
        local total = 0
        for i = loader.at, #loader.list do
            local other = loader.list[i]
            if other.key == entry.key then
                total += other.count
                other.count = if i == loader.at then other.count else 0
            end
        end
        local units = math.max(0, total - (S.counted[entry.key] or 0)) * entry.units
        S.counted[entry.key] = total
        add_stock(entry.product, units)
        loader.units += units
        loader.kept = loader.kept or units > 0
        loader.at += 1
        loader.waited, loader.asked = 0, false
    end
end

-- Getting rid of the whole bag, for when the game will not give up its contents.
-- Only offered once every drug in it is loaded, and asks for a second press.
local function can_ditch()
    return loader == nil and ditch == nil and bag.items == 0 and bag.held > 0
        and (bag_object ~= nil or bag_item ~= nil)
end

local ditch_armed = -100
local function ditch_bag()
    if ditch ~= nil then
        return
    end
    look_in_bag(true)
    if not can_ditch() then
        say(if bag.items > 0 then "Load the bag first" else "No loaded bag on you")
        return
    end
    local now = vise.time.clock()
    local since = now - ditch_armed
    if since > 20 then
        ditch_armed = now
        note("Everything in the bag will be gone, not just drugs. Press Ditch bag again to do it.")
        return
    elseif since < 0.8 then
        return
    end
    ditch_armed = -100
    ditch = { object = bag_object, item = bag_item, step = "item", left = 0 }
    say("Getting rid of the bag")
end

local function object_gone(handle)
    return handle == nil or ask("ENTITY::DOES_ENTITY_EXIST", "h->b", handle) == false
end

local function step_ditch(dt)
    ditch.left -= dt
    if ditch.left > 0 then
        return
    end
    if ditch.step == "item" then
        ditch.step, ditch.left = "detach", 0
        if ditch.item ~= nil and remove_item(ditch.item.inv, ditch.item.hash, "bag") then
            ditch.left = 2
        end
    elseif ditch.step == "detach" then
        ditch.step, ditch.left = "delete", 0
        if not object_gone(ditch.object) then
            ask("PED::DETACH_CARRIABLE_ENTITY", "h,b,b->", ditch.object, true, true)
            ditch.left = 1
        end
    elseif ditch.step == "delete" then
        ditch.step, ditch.left = "check", 0
        if not object_gone(ditch.object) then
            ask("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ditch.object, true, true)
            local b = buffer.create(16)
            buffer.writestring(b, 0, ditch.object, 16)
            ask("ENTITY::DELETE_ENTITY", "buf->", b)
            ditch.left = 1.5
        end
    else
        local object_left = not object_gone(ditch.object)
        ditch = nil
        look_in_bag(true)
        log(string.format("ditch bag: object %s, drugs still listed %d", if object_left then "still there" else "gone", bag.held))
        if bag.held == 0 and not object_left then
            if bag.all == 0 then
                S.counted, counted_bag = {}, nil
            end
            save()
            note("The bag is gone.")
        else
            note("The game kept the bag. Don't fence it, you already sold what's in it.")
        end
    end
end

-- ========================================================================
-- Market
-- ========================================================================
local market = { hot = PRODUCTS[1].id, cold = PRODUCTS[7].id, left = 0 }
local function turn_market()
    market.hot = pick(PRODUCTS).id
    repeat
        market.cold = pick(PRODUCTS).id
    until market.cold ~= market.hot
    market.left = 480
end
turn_market()

local function unit_price(id)
    local price = product_by_id[id].price * (1 + 0.04 * (level() - 1))
    if id == market.hot then
        price *= 1.4
    elseif id == market.cold then
        price *= 0.75
    end
    return price
end

local function round5(n)
    return math.max(5, math.floor(n / 5 + 0.5) * 5)
end

local function buy_from_plug(id)
    local p = product_by_id[id]
    if not PLUG_ENABLED or p == nil then
        return
    end
    if save_generation == nil or not save() then
        say("Save not ready. Nothing charged")
        return
    end
    local cost = round5(p.price * PLUG_PRICE * PLUG_AMOUNT)
    if not pay(cost) then
        say(string.format("You need $%d in cash", cost))
        return
    end
    add_stock(id, PLUG_AMOUNT)
    save()
    say(string.format("Bought %d %s for $%d", PLUG_AMOUNT, p.name, cost))
end

-- ========================================================================
-- Orders
-- ========================================================================
local mode = "closed" -- closed, open or posted
local post = nil -- where the player posted up
local order = nil
local next_order = 0
local meet = nil -- the live encounter

local function order_fair(o)
    local sum = 0
    for _, item in o.items do
        sum += item.n * unit_price(item.id)
    end
    return sum
end

local function roll_kind(trust, walkup, qty)
    local bad = 1 - trust / 100 * 0.85
    local w = {
        good = CHANCES.good,
        cheap = CHANCES.cheap * (0.5 + bad / 2),
        short = CHANCES.short * bad,
        robber = CHANCES.robber * bad * (if walkup then 1.4 else 1) * (1 + qty * 0.05),
        cop = CHANCES.cop * bad * (1 + S.heat / 25),
    }
    local total = 0
    for _, v in w do
        total += v
    end
    local at = rand() * total
    for _, kind in { "good", "cheap", "short", "robber", "cop" } do
        at -= w[kind]
        if at <= 0 then
            return kind
        end
    end
    return "good"
end

local OFFER = { good = { 0.92, 1.12 }, cheap = { 0.55, 0.72 }, short = { 1.0, 1.15 }, robber = { 1.15, 1.45 }, cop = { 1.2, 1.55 } }

-- "3 Cocaine and 2 Ecstasy". An order's items, or what was taken, are lists of { id, n }.
local function goods_text(items)
    local parts = {}
    for _, item in items do
        table.insert(parts, string.format("%d %s", item.n, product_by_id[item.id].name))
    end
    if #parts == 0 then
        return "nothing"
    elseif #parts == 1 then
        return parts[1]
    end
    local last = table.remove(parts)
    return table.concat(parts, ", ") .. " and " .. last
end

local function has_goods(items)
    for _, item in items do
        if stock_of(item.id) < item.n then
            return false
        end
    end
    return true
end

local function order_line(kind, items)
    local key = if kind == "cop" then "order_cop" elseif kind == "robber" then "order_robber" elseif kind == "cheap" then "order_cheap" else "order"
    -- A mix only fits the lines that name the amount and the product together.
    local lines = {}
    for _, line in LINES[key] do
        if #items == 1 or string.find(line, "%d %s", 1, true) then
            table.insert(lines, line)
        end
    end
    local line = pick(lines)
    local at = string.find(line, "%d %s", 1, true)
    if at then
        return string.sub(line, 1, at - 1) .. goods_text(items) .. string.sub(line, at + 5)
    end
    return string.format(line, product_by_id[items[1].id].name, items[1].n)
end

local function in_stock(favourites)
    local out = {}
    for _, id in favourites do
        if stock_of(id) > 0 then
            table.insert(out, id)
        end
    end
    return out
end

local function all_ids()
    local ids = {}
    for _, p in PRODUCTS do
        table.insert(ids, p.id)
    end
    return ids
end

local spots = nil
local function load_spots()
    if spots == nil then
        spots = {}
        for x, y, z, label in string.gmatch(SPOTS, "(%-?%d+),(%-?%d+),(%-?%d+),(%x+)") do
            table.insert(spots, { x = tonumber(x), y = tonumber(y), z = tonumber(z), label = tonumber(label, 16) })
        end
    end
    return spots
end

-- The place's name in the player's own language.
local function place_name(label)
    local out = buffer.create(128)
    local n = ask("VISE::_GET_TEXT_LABEL", "u32,buf,i32->i32", label, out, 128)
    if type(n) == "number" and n > 0 and n < 128 then
        return buffer.readstring(out, 0, n)
    end
    return "the marker"
end

local function find_spot()
    local near = {}
    for _, s in load_spots() do
        local d = distance(s.x, s.y)
        if d >= MEET_DISTANCE_M[1] and d <= MEET_DISTANCE_M[2] then
            table.insert(near, s)
        end
    end
    if #near > 0 then
        local s = pick(near)
        return s.x, s.y, s.z, place_name(s.label)
    end
    -- Out in the sticks: somewhere on foot-friendly ground around the player.
    local angle = rand() * math.pi * 2
    local x, y = P.x + math.cos(angle) * 120, P.y + math.sin(angle) * 120
    return x, y, P.z, "a quiet spot near you"
end

-- The closest place a person can stand, or nil. The game writes a packed vector.
local function safe_coord(x, y, z)
    local out = buffer.create(16)
    if ask("PATH::GET_SAFE_COORD_FOR_PED", "v3,b,buf,i32->b", x, y, z, true, out, 0) ~= true then
        return nil
    end
    return buffer.readf32(out, 0), buffer.readf32(out, 4), buffer.readf32(out, 8)
end

-- Somewhere near the player that is on the same level and not behind a shop
-- wall: same interior (or outdoors, like the player), 7 to 28 m away.
local function near_player(radius)
    local inside = ask("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", P.ped) or 0
    local start = rand() * math.pi * 2
    for i = 0, 11 do
        local angle = start + i * math.pi / 6
        local x, y, z = safe_coord(P.x + math.cos(angle) * radius, P.y + math.sin(angle) * radius, P.z)
        if x ~= nil then
            local d = distance(x, y)
            if d > 7 and d < 28 and math.abs(z - P.z) < 2.5
                and (ask("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z) or 0) == inside then
                return x, y, z, "checked"
            end
        end
    end
    return P.x + math.cos(start) * 8, P.y + math.sin(start) * 8, P.z, "unchecked"
end

local function make_order(walkup, wanted_client)
    local index = wanted_client
    if not walkup and index == nil then
        local free = {}
        for i, c in S.clients do
            if i <= 6 + 2 * level() and not c.burned and #in_stock(CLIENTS[i][2]) > 0 then
                table.insert(free, i)
            end
        end
        -- Strangers text too, so business never dries up when clients go bad.
        if #free > 0 and not chance(STRANGER_CHANCE) then
            index = pick(free)
        end
    end
    local client = if index then CLIENTS[index] else nil
    local choices = in_stock(if client then client[2] else all_ids())
    if #choices == 0 then
        return nil
    end
    local product = pick(choices)
    local trust = if index then S.clients[index].trust else 10
    local most = if walkup then 2 else 2 + 2 * level()
    local qty = math.max(1, math.floor(between(1, most + 1)))
    local kind = roll_kind(trust, walkup, qty)
    if kind == "cop" and not walkup then
        qty += 2
    end
    local items = { { id = product, n = math.min(qty, stock_of(product)) } }
    if chance(MIX_CHANCE) then
        -- More of what they like first, then anything else you carry.
        local others = {}
        for _, list in { choices, in_stock(all_ids()) } do
            for _, id in list do
                if id ~= product and not table.find(others, id) and (#others == 0 or list == choices) then
                    table.insert(others, id)
                end
            end
        end
        local kinds = if not walkup and level() >= 3 and chance(0.35) then 2 else 1
        for _ = 1, math.min(kinds, #others) do
            local id = table.remove(others, math.min(#others, math.floor(rand() * #others) + 1))
            local n = if walkup then 1 else math.max(1, math.floor(between(1, qty / 2 + 2)))
            table.insert(items, { id = id, n = math.min(n, stock_of(id)) })
        end
    end
    qty = 0
    for _, item in items do
        qty += item.n
    end
    local o = {
        client = index, name = if client then client[1] elseif walkup then "Stranger" else "Unknown number", model = if client then client[3] else pick(WALKUP_MODELS),
        kind = kind, items = items, qty = qty, walkup = walkup, left = 75, accepted = false,
    }
    local factor = between(OFFER[kind][1], OFFER[kind][2])
    if kind == "good" and trust > 60 then
        factor += between(0, 0.2) -- regulars tip, so a high offer alone proves nothing
    end
    o.offer = round5(order_fair(o) * factor)
    o.text = order_line(kind, items)
    return o
end

local function clear_route()
    blips:cleanup()
end

local function drop_order()
    order = nil
    next_order = between(ORDER_WAIT_S[1], ORDER_WAIT_S[2])
    clear_route()
end

local function set_route()
    if order ~= nil and order.x ~= nil then
        clear_route()
        blips:add_coord_blip(order.x, order.y, order.z, { color = WorldNav.COLORS.YELLOW, scale = 1.1 })
        blips:set_waypoint(order.x, order.y, order.z)
    end
end

local function new_order(index)
    local o = make_order(false, index)
    if o == nil then
        return false
    end
    o.x, o.y, o.z, o.place = find_spot()
    order = o
    card(o.name, string.format("%s $%d.", o.text, o.offer))
    say(string.format("New text from %s", o.name))
    return true
end

local function accept_order()
    if order == nil or order.accepted then
        return
    end
    order.accepted = true
    order.left = 240 + distance(order.x, order.y) * 0.5
    set_route()
    card(order.name, string.format("Meet me at %s.", order.place))
    say(string.format("Meet %s", order.name))
end

local function trust_change(index, n)
    if index ~= nil then
        local c = S.clients[index]
        c.trust = math.clamp(c.trust + n, 0, 100)
    end
end

local function burn(index)
    if index ~= nil then
        S.clients[index].burned = true
    end
end

-- ========================================================================
-- Meeting a client
-- ========================================================================
-- The choices are drawn by VISE's overlay: a small list at the bottom right, picked
-- with keys 1 to 4, or on a controller with Cross alone: a tap moves the highlight,
-- holding it picks. The D-pad moves it too where the game lets scripts read it.
-- Square, Circle and Triangle are left alone: they punch and get into cars, and the
-- game does not reliably let a script hold that back. The game's own prompts are
-- only used when the overlay does not draw.
local view = nil -- { labels, at, opened, seen, held, letters }: what the overlay shows
local overlay = { ready = false, frames = 0 }
local FONT = "burner/roboto.ttf"

-- Each button as VISE reads it from the controller, and as the game reads it.
-- VISE does not see every controller, so either one counts. The first name of each
-- that reports a press is logged.
local HOLD_TO_PICK_S = 0.45
local BUTTONS = {
    { does = "cross", pads = { "CROSS" }, controls = { "INPUT_CONTEXT_A", "INPUT_SCRIPT_RDOWN" } },
    { does = "down", pads = { "DPAD_DOWN", "DPAD_RIGHT" }, controls = { "INPUT_SCRIPT_PAD_DOWN", "INPUT_FRONTEND_DOWN",
        "INPUT_FRONTEND_NAV_DOWN", "INPUT_GAME_MENU_DOWN", "INPUT_CELLPHONE_DOWN" }, directional = true },
    { does = "up", pads = { "DPAD_UP", "DPAD_LEFT" }, controls = { "INPUT_SCRIPT_PAD_UP", "INPUT_FRONTEND_UP",
        "INPUT_FRONTEND_NAV_UP", "INPUT_GAME_MENU_UP", "INPUT_CELLPHONE_UP" }, directional = true },
}
local MOVE_UD, MOVE_LR = vise.joaat("INPUT_MOVE_UD"), vise.joaat("INPUT_MOVE_LR")
-- Some direction names also follow the left stick. Walking must not move the highlight.
local function stick_moved()
    local ud = ask("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, MOVE_UD) or 0
    local lr = ask("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, MOVE_LR) or 0
    return math.abs(ud) > 0.2 or math.abs(lr) > 0.2
end
for _, button in BUTTONS do
    button.hashes = {}
    for _, name in button.controls do
        table.insert(button.hashes, vise.joaat(name))
    end
end
-- The name that reports the button down, or nil.
local function button_down(button)
    for _, name in button.pads do
        local ok, down = pcall(vise.input.pad_is_down, name)
        if ok and down == true then
            return "VISE " .. name
        end
    end
    for i, hash in button.hashes do
        for _, group in { 0, 2 } do -- the player's controls, then the menu ones
            -- Once a name has worked, the others need no more asking.
            local skip = button.known ~= nil and button.known ~= i * 10 + group
            if not skip and ask("PAD::IS_CONTROL_PRESSED", "i32,u32->b", group, hash) == true then
                if button.directional and stick_moved() then
                    return nil
                end
                button.known = i * 10 + group
                return button.controls[i] .. " in group " .. group
            end
        end
    end
    return nil
end

-- What Cross does otherwise, held back as far as the game allows.
local HELD_BACK = {}
for _, name in { "INPUT_JUMP", "INPUT_SPRINT" } do
    table.insert(HELD_BACK, vise.joaat(name))
end

local hold_back_until = -100
local function hold_back()
    if vise.time.clock() < hold_back_until then
        for _, control in HELD_BACK do
            ask("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, control, true)
        end
    end
end

local function draw_cross(x, y, size, letters, font, u)
    local ui = vise.ui
    ui.draw_rect(x, y, size, size, 0.16, 0.16, 0.2, 1, size / 2)
    local a, b, t = size * 0.29, size * 0.71, 3 * u
    if letters then
        ui.draw_text(x + size * 0.29, y + 2 * u, "A", 1, 1, 1, 1, font)
    else
        ui.draw_line(x + a, y + a, x + b, y + b, 0.55, 0.7, 1, 1, t)
        ui.draw_line(x + b, y + a, x + a, y + b, 0.55, 0.7, 1, 1, t)
    end
end

local function draw_view()
    overlay.frames += 1
    local ui = vise.ui
    local _, height = ui.viewport_size()
    if height <= 0 then
        return
    end
    local u = height / 1080
    -- Asked for from the start, so the font is there when the first client is.
    local font = ui.load_font(FONT, math.clamp(math.floor(23 * u + 0.5), 12, 96))
    local v = view
    -- Hidden while the game's scripts stand still, as on the pause menu.
    if v == nil or vise.time.clock() - v.seen > 0.5 then
        return
    end
    local width = ui.viewport_size()
    local row, w = 42 * u, 290 * u
    for _, label in v.labels do
        w = math.max(w, (ui.measure_text(label, font)) + 72 * u)
    end
    for _, line in v.head do
        w = math.max(w, (ui.measure_text(line, font)) + 32 * u)
    end
    local head = (14 + 26 * #v.head) * u
    local h = head + row * (#v.labels + 1) + 16 * u
    local x, y = width - w - 48 * u, height - h - 150 * u
    ui.draw_rect(x, y, w, h, 0.05, 0.05, 0.08, 0.82, 10 * u)
    for i, line in v.head do
        local c = if i == 1 then { 1, 0.6, 0.8 } else { 0.85, 0.85, 0.9 }
        ui.draw_text(x + 16 * u, y + (10 + 26 * (i - 1)) * u, line, c[1], c[2], c[3], 1, font)
    end
    for i, label in v.labels do
        local top = y + head + 8 * u + (i - 1) * row
        if i == v.at then
            ui.draw_rect(x + 6 * u, top, w - 12 * u, row - 4 * u, 1, 0.35, 0.65, 0.4, 8 * u)
            if v.filled > 0 then
                ui.draw_rect(x + 6 * u, top, (w - 12 * u) * v.filled, row - 4 * u, 1, 0.35, 0.65, 0.75, 8 * u)
            end
        end
        ui.draw_rect(x + 14 * u, top + 4 * u, 30 * u, 30 * u, 1, 1, 1, 0.92, 6 * u)
        ui.draw_text(x + 22 * u, top + 6 * u, tostring(i), 0.05, 0.05, 0.08, 1, font)
        ui.draw_text(x + 56 * u, top + 6 * u, label, 1, 1, 1, 1, font)
    end
    local low = y + head + 8 * u + #v.labels * row
    draw_cross(x + 14 * u, low + 5 * u, 28 * u, v.letters, font, u)
    ui.draw_text(x + 50 * u, low + 6 * u, "tap: next   hold: pick", 0.8, 0.8, 0.85, 1, font)
end

if not GAME_PROMPTS and type(vise.ui) == "table" and type(vise.ui.on_hud) == "function" then
    overlay.ready = pcall(vise.ui.on_hud, function()
        if not overlay.ready then
            return
        end
        local ok, why = pcall(draw_view)
        if not ok then
            overlay.ready, overlay.why = false, tostring(why)
        end
    end)
end

local function close_menu()
    view = nil
    if meet ~= nil and meet.group ~= nil then
        pcall(vise.gameui.group_close, meet.group)
        meet.group = nil
    end
end

local function open_menu(choices)
    close_menu()
    meet.choices = choices
    local labels = {}
    for _, c in choices do
        table.insert(labels, c[1])
    end
    if overlay.ready and vise.ui.available() then
        local now = vise.time.clock()
        if not overlay.told then
            overlay.told = true
            log(string.format("controller: %s, %s, read through %s", tostring(select(2, pcall(vise.input.pad_type))),
                tostring(select(2, pcall(vise.input.pad_name))), tostring(select(2, pcall(vise.input.pad_backend)))))
        end
        -- A button already down does not count until it is let go.
        local o = meet.order
        local head = {}
        if #o.items == 1 then
            table.insert(head, string.format("%s wants %s", o.name, goods_text(o.items)))
            table.insert(head, string.format("You have %d", stock_of(o.items[1].id)))
        else
            table.insert(head, o.name .. " wants a mix")
            for _, item in o.items do
                table.insert(head, string.format("%s (you have %d)", goods_text({ item }), stock_of(item.id)))
            end
        end
        view = { labels = labels, head = head, opened = now, seen = now, frames = overlay.frames, held = { true, true, true }, at = 1, filled = 0, letters = false }
        return
    end
    local ok, id, why = pcall(vise.gameui.group, "", labels)
    if ok and type(id) == "number" then
        meet.group = id
        meet.group_held = { true, true, true, true } -- a button already down does not count
    elseif not meet.keys_logged then
        meet.keys_logged = true
        log("choice prompts unavailable, use number keys: " .. tostring(if ok then why else id))
        local parts = {}
        for i, l in labels do
            table.insert(parts, i .. " " .. l)
        end
        note(table.concat(parts, "  "))
    end
end

-- The game's prompts sit on these buttons, in this order. Asking VISE whether a
-- prompt was pressed took about 105 ms a frame in all, measured, so the prompts are
-- only shown, and the buttons are read directly.
local PROMPT_BUTTONS = {
    { pad = "CROSS", hash = vise.joaat("INPUT_CONTEXT_A") },
    { pad = "SQUARE", hash = vise.joaat("INPUT_CONTEXT_X") },
    { pad = "TRIANGLE", hash = vise.joaat("INPUT_CONTEXT_Y") },
    { pad = "CIRCLE", hash = vise.joaat("INPUT_CONTEXT_B") },
}
local function read_group()
    for i in meet.choices do
        local button = PROMPT_BUTTONS[i]
        local ok, down = pcall(vise.input.pad_is_down, button.pad)
        down = (ok and down == true) or ask("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, button.hash) == true
        local pressed = down and not meet.group_held[i]
        meet.group_held[i] = down
        if pressed then
            log("prompt picked with " .. button.pad)
            return i
        end
    end
    return nil
end

local function read_view()
    local now = vise.time.clock()
    view.seen = now
    if not overlay.ready or (overlay.frames == view.frames and now - view.opened > 1) then
        log("overlay not drawing, using the game's prompts: " .. tostring(overlay.why))
        overlay.ready = false
        open_menu(meet.choices)
        return nil
    end
    view.letters = select(2, pcall(vise.input.pad_type)) == "xbox"
    hold_back_until = now + 0.4 -- a little longer than the choices, until the button is up
    for i, button in BUTTONS do
        local down = button_down(button)
        if down ~= nil and not button.told then
            button.told = true
            log(string.format("controller %s: %s", button.does, down))
        end
        local was_down = view.held[i]
        view.held[i] = down ~= nil
        if button.does == "cross" then
            if down ~= nil and not was_down then
                view.since = now
            elseif down == nil then
                if view.since ~= nil then
                    view.at = view.at % #view.labels + 1
                end
                view.since = nil
            end
            view.filled = if view.since then math.clamp((now - view.since) / HOLD_TO_PICK_S, 0, 1) else 0
            if view.filled >= 1 then
                return view.at
            end
        elseif down ~= nil and not was_down then
            view.at = (view.at - 1 + (if button.does == "down" then 1 else -1)) % #view.labels + 1
        end
    end
    return nil
end

-- The chosen action id, or nil. Number keys 1 to 4 always work.
local function read_menu()
    if meet.choices == nil then
        return nil
    end
    if view ~= nil then
        local picked = read_view()
        if picked ~= nil then
            return meet.choices[picked][2]
        end
    elseif meet.group ~= nil then
        local picked = read_group()
        if picked ~= nil then
            return meet.choices[picked][2]
        end
    end
    for i, c in meet.choices do
        local ok, hit = pcall(vise.input.just_pressed, tostring(i))
        if ok and hit == true then
            return c[2]
        end
    end
    return nil
end

local function set_stage(stage, seconds)
    close_menu()
    meet.choices = nil
    meet.stage, meet.left = stage, seconds or 999
end

-- Lets the client walk off and hands the ped back to the game.
local function let_go(how)
    local ped = meet.ped
    if ped ~= nil and not ped_gone(ped) then
        if ped_down(ped, meet.ignore or false_alarms(ped)) then
            cast:release(ped)
            return
        elseif how == "flee" then
            NpcDirector.set_flee_from_player(ped, P.ped)
        else
            NpcDirector.clear_tasks(ped)
            NpcDirector.set_ambient_wander(ped)
        end
        cast:release(ped)
    end
end

local function end_meet(how)
    close_menu()
    let_go(how)
    meet = nil
    clear_route()
    if order ~= nil then
        drop_order()
    end
    if mode == "posted" then
        next_order = between(WALKUP_WAIT_S[1], WALKUP_WAIT_S[2])
    end
    save()
end

local function lose_goods(o)
    local taken = {}
    for _, item in o.items do
        local n = math.min(item.n, stock_of(item.id))
        if n > 0 then
            add_stock(item.id, -n)
            table.insert(taken, { id = item.id, n = n })
        end
    end
    return taken
end

local function deal_done(o, money)
    S.earned += money
    S.deals += 1
    S.xp += math.floor(money / 4) + 5
    add_heat(if o.walkup then 4 else 2.5)
    trust_change(o.client, 6)
    if o.client ~= nil then
        S.clients[o.client].deals += 1
    end
end

local function show_deal_menu()
    local o = meet.order
    local choices = { { string.format("Sell %s for $%d", goods_text(o.items), o.offer), "sell" } }
    if not meet.final then
        table.insert(choices, { "Ask for more", "raise" })
    end
    if not meet.sized then
        table.insert(choices, { "Size them up", "size" })
    end
    table.insert(choices, { "Walk away", "walk" })
    open_menu(choices)
end

local function greet()
    local o = meet.order
    set_stage("deal", 60)
    clear_route()
    NpcDirector.clear_tasks(meet.ped)
    meet.ignore = false_alarms(meet.ped)
    ask("TASK::TASK_TURN_PED_TO_FACE_ENTITY", "h,h,i32,f32,f32,f32->", meet.ped, P.ped, 1500, 0, 0, 0)
    local key = "hello_" .. o.kind
    card(o.name, pick(LINES[key] or LINES.hello))
    show_deal_menu()
end

local function start_robbery(o)
    set_stage("robbery", 15)
    card(o.name, pick(LINES.rob))
    open_menu({ { "Hand it over", "give" }, { "Refuse", "refuse" } })
end

local function arm(ped)
    NpcDirector.give_loadout(ped, NpcDirector.LOADOUTS.POLICE_OFFICER)
    pcall(vise.native.call, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    NpcDirector.set_combat_target(ped, P.ped)
end

local function start_chase(o, taken)
    meet.taken = taken
    S.robbed += 1
    burn(o.client)
    NpcDirector.set_flee_from_player(meet.ped, P.ped)
    set_stage("chase", 90)
    note(string.format("%s ran off with %s. Take it back!", o.name, goods_text(taken)))
    save()
end

local function sell()
    local o = meet.order
    if not has_goods(o.items) then
        card(o.name, "You don't even have it? Come on.")
        trust_change(o.client, -8)
        end_meet("walk")
        return
    end
    if o.kind == "cop" then
        S.busts += 1
        lose_goods(o)
        burn(o.client)
        add_heat(20)
        card(o.name, pick(LINES.cop))
        ask("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", P.ped, if S.heat > 70 then 3 else 2)
        arm(meet.ped)
        set_stage("bust", 600)
        meet.seen_wanted = false
        save()
        return
    elseif o.kind == "robber" then
        if chance(0.4) then
            card(o.name, pick(LINES.snatch))
            start_chase(o, lose_goods(o))
        else
            start_robbery(o)
        end
        return
    end
    local money = o.offer
    if o.kind == "short" then
        if meet.read == "short" then
            card(o.name, pick(LINES.short_caught))
        else
            money = round5(o.offer * between(0.45, 0.7))
        end
    end
    if cash(money) == nil then
        say("Could not take the cash. Deal off")
        end_meet("walk")
        return
    end
    lose_goods(o)
    deal_done(o, money)
    if money < o.offer then
        trust_change(o.client, -20)
        note(string.format("%s $%d of $%d.", pick(LINES.short), money, o.offer))
    else
        card(o.name, pick(LINES.paid))
        say(string.format("Sold %s for $%d", goods_text(o.items), money))
    end
    end_meet("walk")
end

local function raise_price()
    local o = meet.order
    local fair = order_fair(o)
    meet.raises = (meet.raises or 0) + 1
    if o.kind == "cheap" then
        local new = round5(math.min(o.offer + fair * 0.14, fair * 0.95))
        meet.final = new <= o.offer or meet.raises >= 3
        if new > o.offer then
            o.offer = new
            card(o.name, pick(LINES.raise_yes))
        else
            card(o.name, pick(LINES.raise_no))
        end
    elseif o.kind == "robber" or o.kind == "cop" then
        -- Somebody who will never pay agrees to anything. That is the tell.
        o.offer = round5(o.offer * 1.15)
        meet.final = meet.raises >= 3
        card(o.name, pick(LINES.raise_shady))
    else
        local trust = if o.client then S.clients[o.client].trust else 10
        meet.final = true
        if chance(0.4 + trust / 250) then
            o.offer = round5(o.offer * 1.12)
            card(o.name, pick(LINES.raise_yes))
        elseif chance(0.3) then
            card(o.name, pick(LINES.raise_leave))
            trust_change(o.client, -6)
            end_meet("walk")
            return
        else
            card(o.name, pick(LINES.raise_no))
        end
    end
    show_deal_menu()
end

local function size_up()
    local o = meet.order
    meet.sized = true
    if chance(0.62 + 0.05 * level()) then
        meet.read = o.kind
        note(pick(LINES["size_" .. o.kind]))
    else
        note(pick(LINES.size_none))
    end
    show_deal_menu()
end

local function walk_away()
    local o = meet.order
    if o.kind == "robber" and chance(0.4) then
        start_robbery(o)
        return
    end
    if o.kind == "good" or o.kind == "cheap" then
        trust_change(o.client, -4)
        card(o.name, pick(LINES.walk))
    elseif o.kind == "cop" then
        S.xp += 25
        burn(o.client)
        note("They talk into their collar as you leave. Good call.")
    end
    end_meet("walk")
end

local function recover()
    for _, item in meet.taken do
        add_stock(item.id, item.n)
    end
    S.xp += 30
    note(string.format("You got %s back.", goods_text(meet.taken)))
end

local ACTIONS = {
    sell = sell,
    raise = raise_price,
    size = size_up,
    walk = walk_away,
    give = function()
        start_chase(meet.order, lose_goods(meet.order))
    end,
    refuse = function()
        local o = meet.order
        burn(o.client)
        if chance(0.35 + 0.05 * level()) then
            card(o.name, pick(LINES.rob_backs_off))
            S.xp += 20
            end_meet("flee")
        else
            arm(meet.ped)
            set_stage("fight", 120)
            save()
        end
    end,
}

local function walk_to_player()
    ask("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", meet.ped, P.ped, -1, 1.8, 1.0)
end

-- The client appears near the player and walks up, for orders and walk-ups alike.
local function spawn_client(o, again)
    local tries = if again then meet.tries + 1 else 1
    local left = if again then meet.patience elseif o.walkup then 45 else 150
    meet = { order = o, stage = "spawning", left = 20, tries = tries, patience = left, waited = 0, nag = 0 }
    local mine = meet
    local x, y, z, how = near_player(if tries > 1 then 10 else 18)
    cast:spawn_async({
        model = o.model, x = x, y = y, z = z, heading = WorldNav.heading_between(x, y, P.x, P.y),
        block_non_temp_events = true, behavior = "none", tag = "client", timeout_ms = 12000,
    }, function(ped, err)
        if meet ~= mine then
            if ped ~= nil then
                cast:delete(ped)
            end
            return
        end
        if ped == nil then
            log("client did not spawn: " .. tostring(err) .. " (" .. o.model .. ")")
            note(o.name .. " didn't show up.")
            end_meet("keep")
            return
        end
        log(string.format("client spawned %.0f m away, %+.1f m up (%s, try %d)", distance(x, y), z - P.z, how, tries))
        meet.ped, meet.stage, meet.left = ped, "waiting", meet.patience
        clear_route()
        meet.blip = blips:add_coord_blip(x, y, z, { color = WorldNav.COLORS.YELLOW, scale = 0.9 })
        walk_to_player()
        if tries == 1 and not o.walkup then
            note(o.name .. " sees you and is walking over.")
        end
    end)
end

-- Keeps a client coming: follows the player, moves the blip, and starts over
-- closer when somebody is stuck or ended up on another level.
local function guide_client(dt, away)
    local o = meet.order
    meet.waited += dt
    meet.nag += dt
    if meet.nag < 1 then
        return
    end
    meet.nag = 0
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", meet.ped, false)
    if not ok or type(x) ~= "number" then
        return
    end
    if meet.blip ~= nil then
        blips:set_blip_coords(meet.blip, x, y, z)
    end
    local other_level = math.abs(z - P.z) > 5 and distance(x, y) < 30
    if meet.waited > 25 or (other_level and meet.waited > 4) then
        log(string.format("client stuck %.0f m away, %+.1f m up", away, z - P.z))
        if meet.tries < 4 and away < 60 then
            meet.patience = meet.left
            cast:delete(meet.ped)
            clear_route()
            spawn_client(o, true)
            return
        end
        meet.waited = 0
    end
    if math.floor(meet.waited) % 5 == 4 then
        walk_to_player()
    end
end

local function step_meet(dt)
    local o, ped = meet.order, meet.ped
    meet.left -= dt
    if meet.stage == "spawning" then
        if meet.left <= 0 then
            say(o.name .. " didn't show up")
            end_meet("keep")
        end
        return
    end
    local gone = ped_gone(ped)
    local dead = not gone and ped_dead(ped)
    local away = if gone then 999 else ped_distance(ped) or 999

    if meet.stage == "waiting" or meet.stage == "deal" then
        if gone or dead then
            burn(o.client)
            if dead and away < 30 then
                add_heat(12)
            end
            say(o.name .. " is not buying anything now")
            end_meet("keep")
        elseif P.dead then
            end_meet("walk")
        elseif P.wanted > 0 and away < 40 then
            card(o.name, pick(LINES.wanted))
            trust_change(o.client, -5)
            end_meet("flee")
        elseif meet.stage == "waiting" then
            if away < (if P.in_car then 5.5 else 3.5) and P.speed < 2.5 then
                greet()
            elseif meet.left <= 0 or away > 160 then
                say(o.name .. " got tired of waiting")
                trust_change(o.client, -5)
                end_meet("walk")
            else
                guide_client(dt, away)
            end
        elseif away > 8 or meet.left <= 0 then
            walk_away()
        end
    elseif meet.stage == "robbery" then
        if gone or dead then
            note("They won't be robbing anyone else.")
            burn(o.client)
            S.xp += 30
            end_meet("keep")
        else
            if meet.left <= 0 or away > 12 then
                ACTIONS.refuse()
            end
        end
    elseif meet.stage == "chase" then
        local down = not gone and ped_down(ped, meet.ignore)
        if down and not meet.beaten then
            meet.beaten, meet.left = true, math.max(meet.left, 60)
            log("thief is down: " .. down)
            note(string.format("%s is down. Walk up to take back %s.", o.name, goods_text(meet.taken)))
        end
        if meet.beaten and not P.dead and (away < 5 or (gone and (meet.last_away or 99) < 15)) then
            recover()
            end_meet("keep")
        elseif gone or P.dead or meet.left <= 0 or (away > 150 and not meet.beaten) then
            note(string.format("%s got away with %s.", o.name, goods_text(meet.taken)))
            end_meet("walk")
        end
        if meet ~= nil and not gone then
            meet.last_away = away
        end
    elseif meet.stage == "fight" then
        if P.dead then
            S.robbed += 1
            local n = lose_goods(o)
            note(string.format("They took %s off you.", goods_text(n)))
            end_meet("walk")
        elseif gone or ped_down(ped, meet.ignore) then
            S.xp += 40
            note("Word gets around: you don't get robbed.")
            end_meet("keep")
        elseif away > 120 or meet.left <= 0 then
            end_meet("walk")
        end
    elseif meet.stage == "bust" then
        meet.seen_wanted = meet.seen_wanted or P.wanted > 0
        local caught = P.dead or ask("PLAYER::IS_PLAYER_BEING_ARRESTED", "h,b->b", P.ped, true) == true
        if caught then
            for id, n in S.stock do
                S.stock[id] = math.floor(n / 2)
            end
            mode, post = "closed", nil
            note("Busted. Half your street stock is gone.")
            end_meet("walk")
        elseif (meet.seen_wanted and P.wanted == 0) or meet.left <= 0 then
            S.xp += 50
            note("You shook them. Lie low for a while.")
            end_meet(if gone or dead then "keep" else "walk")
        end
    end
end

-- ========================================================================
-- Opening, posting up, lying low
-- ========================================================================
local function close_up(text)
    mode, post = "closed", nil
    if meet == nil and order ~= nil then
        drop_order()
    end
    say(text or "Closed")
end

local function open_up()
    if stock_total() == 0 then
        say("No stock. Load your bag first")
        return
    end
    mode, post, next_order = "open", nil, between(5, 15)
    say("Open. Wait for texts")
end

local function post_up()
    if stock_total() == 0 then
        say("No stock. Load your bag first")
    elseif P.in_car then
        say("Get out of the car first")
    elseif meet ~= nil then
        say("Finish this deal first")
    else
        if order ~= nil then
            drop_order()
        end
        mode, post, next_order = "posted", { x = P.x, y = P.y, z = P.z }, between(5, 12)
        say("Posted up. Stay close")
    end
end

local function bribe_cost()
    return round5(400 + S.heat * 25)
end

local function bribe()
    if S.heat < 10 then
        say("You're not hot enough to bother")
    elseif save_generation == nil or not save() then
        say("Save not ready. Nothing charged")
    elseif not pay(bribe_cost()) then
        say(string.format("You need $%d in cash", bribe_cost()))
    else
        S.heat = math.max(0, S.heat - 40)
        save()
        say("Somebody lost your file")
    end
end

local function text_client(index)
    local c = S.clients[index]
    if c == nil then
        return
    elseif c.burned then
        say("That number is dead")
    elseif index > 6 + 2 * level() then
        say("They don't know you yet")
    elseif mode ~= "open" then
        say("Open for business first")
    elseif order ~= nil or meet ~= nil then
        say("Finish this deal first")
    elseif c.trust < 35 then
        say("They don't trust you enough yet")
    elseif not new_order(index) then
        say("You have nothing they want")
    end
end

local function on_mission()
    local ok, flag = pcall(vise.gameui.mission_flag)
    return ok and flag == true
end

local function step_business(dt)
    market.left -= dt
    if market.left <= 0 then
        turn_market()
    end
    S.heat = math.max(0, S.heat - dt / (if mode == "closed" then 15 else 35))

    if meet ~= nil then
        step_meet(dt)
        return
    end
    if order ~= nil then
        order.left -= dt
        if not order.accepted then
            if order.left <= 0 then
                say(order.name .. " found somebody else")
                drop_order()
            end
        elseif P.dead then
            drop_order()
        elseif order.left <= 0 then
            card(order.name, "Where were you? Forget it.")
            trust_change(order.client, -8)
            drop_order()
        elseif distance(order.x, order.y) < 45 and P.speed < 9 then
            spawn_client(order)
        end
        return
    end
    if mode == "closed" then
        return
    end
    if stock_total() == 0 then
        close_up("Sold out")
        return
    end
    if mode == "posted" and distance(post.x, post.y) > 35 then
        close_up("You left your spot")
        return
    end
    next_order -= dt
    if next_order > 0 then
        return
    end
    if P.wanted > 0 or P.dead or on_mission() then
        next_order = 10
        return
    end
    if mode == "open" then
        if not new_order(nil) then
            next_order = 20
        end
    elseif P.in_car then
        next_order = 5
    else
        local o = make_order(true, nil)
        next_order = between(WALKUP_WAIT_S[1], WALKUP_WAIT_S[2])
        if o ~= nil then
            spawn_client(o)
        end
    end
end

-- ========================================================================
-- Phone app link: status out, commands in
-- ========================================================================
local beat, last_seq = 0, -1

local function publish()
    beat += 1
    local stock, clients = {}, {}
    for _, p in PRODUCTS do
        table.insert(stock, { p.name, stock_of(p.id), math.floor(unit_price(p.id) + 0.5),
            if p.id == market.hot then 1 elseif p.id == market.cold then -1 else 0,
            round5(p.price * PLUG_PRICE * PLUG_AMOUNT) })
    end
    for i, c in S.clients do
        local likes = {}
        for _, id in CLIENTS[i][2] do
            table.insert(likes, product_by_id[id].name)
        end
        table.insert(clients, { CLIENTS[i][1], math.floor(c.trust), if c.burned then 1 else 0, c.deals, table.concat(likes, ", "),
            if i <= 6 + 2 * level() then 1 else 0 })
    end
    local street = 0
    for id, n in S.stock do
        street += n * unit_price(id)
    end
    local at = level()
    local current = order or (if meet then meet.order else nil)
    vise.storage.set("status", {
        beat = beat, ack = last_seq, ready = save_generation ~= nil, message = message, message_id = message_id,
        mode = mode, heat = math.floor(S.heat), units = stock_total(), street = math.floor(street),
        bag_value = bag.value, bag_items = bag.items, bag_text = bag.text, loading = loader ~= nil or ditch ~= nil, can_ditch = can_ditch(),
        level = at, level_name = LEVELS[at][2], xp = S.xp, next_xp = if LEVELS[at + 1] then LEVELS[at + 1][1] else 0,
        earned = S.earned, deals = S.deals, robbed = S.robbed, busts = S.busts, bribe = bribe_cost(),
        plug = if PLUG_ENABLED then PLUG_AMOUNT else 0, meeting = meet ~= nil,
        order = if current then { name = current.name,
            -- For a phone app from before mixed orders that is still running.
            product = if #current.items == 1 then product_by_id[current.items[1].id].name else "mixed goods",
             goods = goods_text(current.items), qty = current.qty, offer = current.offer,
            text = current.text, place = current.place or "Right here", accepted = current.accepted or current.walkup, left = math.max(0, math.floor(current.left)) } else false,
        stock = stock, clients = clients,
    })
end

local function follow_save()
    if type(vise.gameui) ~= "table" or type(vise.gameui.save_get) ~= "function" then
        return
    end
    local ok, generation, payload, why = pcall(vise.gameui.save_get, SAVE_NAME)
    if not ok or type(generation) ~= "number" then
        save_generation = nil
        return
    end
    if generation == loaded_generation then
        return
    end
    if loaded_generation ~= nil then
        close_menu()
        scanning = nil
        meet, order, loader, ditch = nil, nil, nil, nil
        mode, post = "closed", nil
        cast:cleanup("delete")
        clear_route()
    end
    loaded_generation = generation
    S = if type(payload) == "string" then decode(payload) else new_state()
    save_generation = if why == "not_read" then nil else generation
    log(string.format("save loaded: level %d, %d units (%s)", level(), stock_total(),
        if why == "not_read" then "NOT READABLE, load it again" elseif type(payload) == "string" then "from this save" else "new"))
    publish()
end

local COMMANDS = {
    open = open_up,
    close = close_up,
    load = start_load,
    ditch = ditch_bag,
    post = post_up,
    accept = accept_order,
    route = set_route,
    bribe = bribe,
    decline = function()
        if order ~= nil and meet == nil then
            if order.accepted then
                trust_change(order.client, -8)
            end
            say("Told " .. order.name .. " no")
            drop_order()
        end
    end,
}

local function command_seq(raw)
    if type(raw) ~= "string" or string.match(raw, '"menu_id"%s*:%s*"([^"]*)"') ~= MENU_ID then
        return nil
    end
    return tonumber(string.match(raw, '"seq"%s*:%s*(%d+)'))
end

local function poll_command()
    local raw = vise.menu.poll_cmd()
    local seq = command_seq(raw)
    if seq == nil or seq == last_seq then
        return
    end
    last_seq = seq
    follow_save()
    local item = string.match(raw, '"item_id"%s*:%s*"([^"]*)"') or ""
    local verb, number = string.match(item, "^(%a+):?(%d*)$")
    local id_before, shown_before = message_id, shown
    if P.ready and COMMANDS[verb] then
        COMMANDS[verb]()
    elseif P.ready and verb == "buy" and PRODUCTS[tonumber(number) or 0] then
        buy_from_plug(PRODUCTS[tonumber(number)].id)
    elseif P.ready and verb == "text" and tonumber(number) then
        text_client(tonumber(number))
    end
    -- The phone may not redraw until the next button press, so the answer to a
    -- command is shown on the HUD too.
    if message_id ~= id_before and shown == shown_before then
        note(message)
    end
    publish()
end

-- ========================================================================
-- Main loop
-- ========================================================================
last_seq = command_seq(vise.menu.poll_cmd()) or -1

local clocks = { slow = 0, bag = 0, status = 0, save = 0, cmd = 0 }

-- Frame rate and script time, logged after each deal to show what a slowdown is from.
local speed = { before = nil, frames = 0, time = 0, spent = 0, worst = 0, longest = 0, in_deal = false }
local function now_ms()
    return if type(vise.perf) == "table" and vise.perf.now_ms then vise.perf.now_ms() else 0
end
local function measure(dt, spent)
    local in_deal = meet ~= nil and (meet.stage == "deal" or meet.stage == "robbery")
    if in_deal ~= speed.in_deal then
        if speed.in_deal and speed.time > 0.5 then
            log(string.format("deal speed (%s): %.0f updates a second with choices up, %.0f before, %.0f with nobody around, longest frame %.0f ms, script %.2f ms a frame (worst %.1f)",
                if overlay.ready then "overlay" else "game prompts", speed.frames / speed.time, speed.before or 0, speed.usual or 0, speed.longest * 1000, speed.spent / speed.frames, speed.worst))
        elseif in_deal and speed.time > 0 then
            speed.before = speed.frames / speed.time
        end
        speed.in_deal = in_deal
        speed.frames, speed.time, speed.spent, speed.worst, speed.longest = 0, 0, 0, 0, 0
    elseif not in_deal and speed.time > 10 then
        if meet == nil then
            speed.usual = speed.frames / speed.time
        end
        speed.frames, speed.time, speed.spent, speed.worst, speed.longest = 0, 0, 0, 0, 0
    end
    speed.frames += 1
    speed.time += dt
    speed.spent += spent
    speed.worst = math.max(speed.worst, spent)
    speed.longest = math.max(speed.longest, dt)
end

local function tick(dt)
    dt = math.clamp(dt, 0, 1)
    WorldNav.tick()
    cast:tick(dt)
    if meet ~= nil and meet.choices ~= nil and P.ready then
        -- Presses last one frame, so menus are read every tick.
        local action = read_menu()
        if action ~= nil then
            ACTIONS[action]()
        end
    end
    hold_back()
    if scanning ~= nil and P.ready and advance_scan(scanning, 8, false) then
        scanning = nil
    end
    clocks.slow += dt
    if clocks.slow < 0.1 then
        return
    end
    local step = clocks.slow
    clocks.slow = 0
    follow_save()
    read_player()
    clocks.cmd += step
    if clocks.cmd >= (if meet ~= nil then 0.4 else 0.2) then
        clocks.cmd = 0
        poll_command()
    end
    if P.ready then
        if loader ~= nil then
            step_load(step)
        elseif ditch ~= nil then
            step_ditch(step)
        end
        step_business(step)
        clocks.bag += step
        -- Never while a client is here.
        if clocks.bag > 4 and loader == nil and ditch == nil and meet == nil and scanning == nil then
            clocks.bag = 0
            scanning = new_scan()
        end
    end
    clocks.save += step
    if clocks.save > 30 and meet == nil then
        clocks.save = 0
        save()
    end
    clocks.status += step
    if clocks.status > (if meet ~= nil then 3 else 1.5) then
        clocks.status = 0
        publish()
    end
end

local tick_errors = {}
vise.on_tick(function(dt)
    local started = now_ms()
    -- VISE stops a script for good at its first error, which would leave the
    -- phone app without an answer. Log the error and carry on instead.
    local ok, why = pcall(tick, dt)
    if not ok and not tick_errors[tostring(why)] then
        tick_errors[tostring(why)] = true
        log("ERROR: " .. tostring(why))
        scanning = nil
        pcall(note, "Something went wrong in Burner. It's written in vise.log.")
        pcall(publish)
    end
    measure(dt, now_ms() - started)
end)

vise.on_unload(function(reason)
    if reason ~= "shutdown" then
        close_menu()
    end
end)

publish()
log("ready")
