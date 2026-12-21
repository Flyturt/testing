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
--   * Every customer is made up as you go, and remembers you: name, taste, budget,
--     trust and looks. Some of them are not who they seem.
--   * Drop bag leaves part of the stock on the ground somewhere, marked on the map.
--   * People you crossed come back as rivals, climb ranks and remember why.
--   * Stock, heat and reputation are kept inside each story save. People are kept
--     in scripts/.data/burner.json, so they remember through reloads.

local MENU_ID = "burner"
local SAVE_NAME = "iFruit Burner"

-- ========================================================================
-- Settings you can change
-- ========================================================================
local PLUG_ENABLED = true -- lets you buy stock from the plug in the app
local PLUG_PRICE = 0.75 -- share of the street price the plug charges
local PLUG_AMOUNT = 5 -- units per purchase
local ORDER_WAIT_S = { 25, 70 } -- seconds between texted orders while open
local PASSERBY_CHANCE = 0.6 -- how often a walk-up is somebody already on the street, when there is one
local OFFER_YES = 0.5 -- how often a stranger you offer drugs to is interested, a little more per level
local OFFER_SCARED = 0.25 -- how often one who is not makes trouble about it
local WALKUP_WAIT_S = { 15, 40 } -- seconds between walk-ups while posted up
local MEET_DISTANCE_M = { 90, 650 } -- how far away a meeting can be
local MESSAGE_S = 4 -- seconds a text or a spoken line stays on screen
local NOTE_S = 3 -- seconds a short note stays on screen
local CASH_S = 3 -- seconds a cash notice stays on screen
local ANIMATIONS = true -- hand-offs, paying and hands up
local ARRIVE_STILL_S = 4 -- how long you stand still at the meeting spot before they come
local CAR_CHANCE = 0.45 -- how often somebody who texted you comes by car
local CAR_STAY = 0.5 -- how often an honest one stays at the wheel and deals through the window
local DEAL_SCENES = 0.65 -- how often a deal goes some other way than usual
local MORE_CHANCE = 0.3 -- how often a happy customer wants something else too
local GAME_PROMPTS = true -- the deal choices as the game's own prompts; false draws Burner's own menu
local MIX_CHANCE = 0.4 -- how often somebody wants more than one kind, when you have them
local NEW_CHANCE = 0.35 -- how often a text comes from somebody new, once you know a few people
local NEW_WALKUP_CHANCE = 0.75 -- the same for people who walk up to you
local PEOPLE_MAX = 60 -- how many people are remembered per playthrough
local DRIFT_ORDERS = 80 -- a contact you don't deal with for this many orders drifts off
local SAME_LOOKS = true -- people come back with the same face and clothes
local CASH_NOTICE = true -- shows every cash payment
local RIVALS = true -- people you crossed come back for you
local RIVAL_EVERY_S = 900 -- at least this long between rivals turning up in person, while you deal
local RIVAL_TEXT_S = { 240, 540 } -- seconds between their texts
local RIVALS_MAX = 6 -- how many are after you at once
local RIVAL_SURVIVES = 0.15 -- how often one you killed turns out to be alive, once each
local RIVAL_PEACE = 0.55 -- after losing three times: how often they want peace instead of one last fight
local RIVAL_PAYS = 0.45 -- how often a coward you beat pays to be left alone, when their turn comes
local RIVAL_LUCK = 0.15 -- how often one does something out of character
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

-- The fixed clients from before customers were generated. Ones you had dealt with
-- are moved over as people, and everybody uses their looks.
local OLD_CLIENTS = {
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
    -- When you walk up to somebody and offer.
    offer_yes = { "Depends. What you got?", "Shh, not so loud. Yeah, maybe.", "Funny, I was just looking.", "You're not a cop, right? Okay. Show me." },
    offer_no = { "No thanks, man.", "Do I look like I want that?", "I'm good.", "Not my thing.", "Get lost.", "Nah, I quit." },
    offer_scared = { "What?! I'm calling the cops!", "Get away from me! Somebody help!", "There are kids around here! I'm reporting you." },
    -- Ways of talking. Everybody has one; "order" above is the plain one.
    order_polite = {
        "Hi! Could I get %d %s please?",
        "Good evening. %d %s, if it's no trouble?",
        "Sorry to bother you. %d %s when you're free?",
    },
    order_nervous = {
        "ok so like %d %s. is this number safe",
        "%d %s. delete this after",
        "need %d %s but please be quick ok",
    },
    order_party = {
        "BIG night. %d %s!!",
        "Party at mine, bring %d %s!",
        "%d %s and you're a legend",
    },
    -- What people say when you meet again, by what happened last time.
    back_sold = { "You again. Good. %s last time was solid.", "Told everybody about you after %s.", "Same as %s last time? Nah, this is better." },
    back_stood = { "You actually came this time.", "Last time I stood here like an idiot. Not again." },
    back_walked = { "You gonna walk off again, or do we do this?", "Changed your mind since last time?" },
    back_short = { "About last time... I was tired. Can't count when I'm tired.", "We're good about last time, right?" },
    back_leaned = { "I got all of it this time. Count it. Please.", "No need for any of that today, okay?" },
    back_peace = { "Still cool, right? Right.", "No hard feelings. Let's do business." },
    -- Rivals, by what happened last. %s is what it was about; lines with it are skipped when there is nothing to name.
    rival_beaten = { "You put me on the ground over %s. My turn.", "Remember me? I remember the pavement.", "You hit like a bus. Let's see you do it twice.", "I had to tell people I fell down the stairs." },
    rival_robbed = { "Miss me? %s was so easy I came back.", "My favourite shop. Same again.", "You really should've moved corners.", "Last time was fun. For me." },
    rival_refused = { "You said no last time. Try that again.", "I've been thinking about you saying no to me.", "This time I brought a better argument." },
    rival_killed = { "You should've checked for a pulse.", "Surprise. Doctors are amazing.", "I died for four minutes. Guess who I thought about.", "Buried me a little early, didn't you?" },
    rival_bust = { "You were hard to find." },
    rival_last = { "This ends today. You or me.", "No more rounds after this one.", "I'm done losing to you. Last time." },
    rival_peace = { "I'm tired, man. Can we stop this?", "We both got better things to do. Truce?", "You win, okay? Let me buy from you like a normal person." },
    rival_pay = { "Please, just take this and leave me alone!", "Here! It's all I have! We're even, right?", "I don't want trouble. Take it. Please." },
    rival_yes = { "For real? Okay. Okay! I'll text you.", "Deal. You won't regret it." },
    rival_no = { "Then watch your back.", "Your funeral." },
    text_beaten = { "My jaw still clicks because of you.", "I know where you sell. Just so you know.", "Sleep well? I don't. I'm planning.", "Bet you feel real big right now." },
    text_robbed = { "Thanks again for %s lol", "When are you restocking? Asking for me.", "Told everybody how easy you were.", "You still mad? haha" },
    text_refused = { "Next time I'm not asking.", "You got lucky. That's all it was." },
    text_killed = { "Guess who's out of hospital.", "You missed the important bits.", "Boo." },
    text_warn = { "Hey, somebody called %s is asking around about you.", "You know a %s? They were here. Not friendly.", "Careful today. %s is telling people they'll get you.", "Saw %s with some friends. They said your name." },
    -- Deals that go another way, see "Deals that go differently".
    scene_hurry = { "I've got ten seconds. You in or not?", "Ride's waiting. Extra if we do this right now.", "Quick quick quick. Keep the change." },
    scene_taste = { "How do I know it's any good? Let me try one.", "First one's free, right? That's how this works.", "Gimme a taste. If it's good, I pay more." },
    scene_trade = { "I don't have all of it in cash. But I got this.", "Half cash, half goods. You come out ahead.", "Cash is tight. You take trades?" },
    scene_stroll = { "Not here. Walk with me.", "Too many eyes. Come on, keep up.", "Let's walk and talk." },
    hurry_gone = { "Too slow. Forget it.", "That's my ride. Never mind." },
    taste_good = { "Oh. Oh, that's good. Okay, here's a bit extra.", "Yeah. Yeah, that's the stuff." },
    taste_bad = { "Nah. Tastes like aspirin.", "That's it? I'm good, thanks." },
    taste_ok = { "Fine, I'll take your word for it.", "Worth a try. Okay, let's do it." },
    taste_no = { "No taste, no deal.", "Then how do I know you're not selling me flour?" },
    cash_ok = { "Fine, cash. Happy?", "Alright, I was saving that, but okay." },
    cash_no = { "Then I can't help you.", "That's all I got. Another time." },
    stroll_here = { "Okay, this is good. Let's do it.", "Nobody's looking. Now." },
    stroll_stay = { "Out here? You're brave. Fine.", "Okay, okay. Quickly then." },
    stroll_no = { "In front of everybody? No way.", "Then no deal." },
    more = { "Wait, you got %s too? How much for %d?", "Since you're here. %s, maybe %d?", "Oh, and %s. Can you do %d?" },
    back_warned = { "No cops this time? Good." },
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
    -- When they hand over too little: some hope you don't notice, some really have no more.
    short = { "That's all of it, yeah?", "It's all there. Trust me.", "Okay, we're good. See you.", "Count it later, I'm in a hurry." },
    short_light = { "I'm a bit light today. You know I'm good for it.", "That's all I got on me, I swear.", "I get paid Friday, okay?", "Rent was due, man. This is what I have." },
    short_refuse = { "You got your money. We're done.", "That was the price. Read your texts.", "What are you gonna do about it?", "I don't know what you're talking about." },
    short_swear = { "Check my pockets! There's nothing else!", "I told you, that's everything!", "I swear on my mother, I'm empty." },
    short_pays = { "Okay! Okay! Here, take it!", "Alright, relax! It's all there now.", "Fine! Just don't hurt me!", "I was gonna give it to you, I swear!" },
    short_back = { "Take it back then! I don't have the cash!", "Here, keep your stuff. Just let me go." },
    short_runs = { "Catch me if you can!", "Nope. Nope nope nope.", "Help! Somebody help!" },
    short_fights = { "You want it? Come and take it!", "Big mistake.", "Nobody talks to me like that!" },
    short_thanks = { "For real? I won't forget that.", "You're alright, you know that?", "I'll make it up to you. Promise." },
    rob = { "Hand it over. All of it. Now.", "Change of plan. Give me the bag.", "Don't be stupid. Drop it." },
    rob_backs_off = { "Whoa, okay! Crazy! I'm gone!", "Not worth it, man!" },
    snatch = { "Thanks, sucker!", "Too slow!" },
    cop_chase = { "Stop! Police!", "Don't you run from me!", "You're not going anywhere!" },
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
    local started = vise.time.clock()
    local ok, a = pcall(vise.native.call, native, signature, ...)
    -- Calls that make the game stutter, for finding lag. Only the first 40 are logged.
    local took = vise.time.clock() - started
    if took > 0.02 and (failed[0] or 0) < 40 then
        failed[0] = (failed[0] or 0) + 1
        log(string.format("slow: %s took %.0f ms", native, took * 1000))
    end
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
    local s = { heat = 0, xp = 0, earned = 0, deals = 0, robbed = 0, busts = 0, stock = {}, counted = {}, stashes = {} }
    return s
end

local S = new_state()
local save_generation = nil
local loaded_generation = nil

local function encode(s)
    local stock, counted = {}, {}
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
    local stashes = {}
    for _, bag in s.stashes do
        local items = {}
        for id, n in bag.items do
            table.insert(items, id .. ":" .. n)
        end
        table.insert(stashes, string.format("%.1f,%.1f,%.1f,%s", bag.x, bag.y, bag.z, table.concat(items, ",")))
    end
    -- The tag says whose people in burner.json belong to this playthrough.
    return string.format("v2|%d,%d,%d,%d,%d,%d|%s|%s|%s|%s", math.floor(s.heat), s.xp, s.earned, s.deals, s.robbed, s.busts,
        table.concat(stock, ","), table.concat(counted, ","), s.tag or "", table.concat(stashes, ";"))
end

local function decode(text)
    local s = new_state()
    local parts = string.split(text, "|")
    if (parts[1] ~= "v1" and parts[1] ~= "v2") or #parts < 5 then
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
    if parts[1] == "v2" then
        s.tag = string.match(parts[5], "^%w+$")
        for _, text in string.split(parts[6] or "", ";") do
            local x, y, z, items = string.match(text, "^(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+),(.+)$")
            local bag = { x = tonumber(x), y = tonumber(y), z = tonumber(z), items = {} }
            for id, count in string.gmatch(items or "", "(%a+):(%d+)") do
                if product_by_id[id] then
                    bag.items[id] = math.min(tonumber(count) :: number, 1e6)
                end
            end
            if bag.x and bag.y and bag.z and next(bag.items) ~= nil then
                table.insert(s.stashes, bag)
            end
        end
        return s
    end
    -- From before 0.2.0: the 16 fixed clients were in the save.
    s.moved = {}
    for i, trust, burned, deals in string.gmatch(parts[5], "(%d+):(%d+):(%d+):(%d+)") do
        if OLD_CLIENTS[tonumber(i)] and tonumber(deals) > 0 then
            table.insert(s.moved, { index = tonumber(i), trust = math.clamp(tonumber(trust) :: number, 0, 100),
                burned = burned == "1", deals = tonumber(deals) })
        end
    end
    return s
end

local people = { list = {}, turn = 0, next_id = 1, last = nil, dirty = false } -- see "People" below
local function save()
    if save_generation == nil then
        return false
    end
    people.save()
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
-- People: everybody you have dealt with, kept in this script's own file
-- ========================================================================
-- { id (0 until you know them), name, female, model, likes, budget 1 to 3, voice,
--   lean, temper, trust, deals, burned, last (turn), past, past_goods, look }
-- past is what happened last: sold, short, stood, walked, warned, robbed, refused,
-- beaten, killed, bust or spotted.
-- (declared above, next to save)
do
local MODELS = table.clone(WALKUP_MODELS)
for _, c in OLD_CLIENTS do
    table.insert(MODELS, c[3])
end
local NAMES_F = { "Roxy", "Kayla", "Destiny", "Marta", "Tina", "Jolene", "Brandi", "Yesenia", "Crystal", "Nadia", "Paloma", "Gigi",
    "Sherri", "Tasha", "Luz", "Amber", "Dani", "Renee", "Candice", "Ximena", "Faye", "Monique", "Trish", "Carmen", "Jada", "Lorna",
    "Stevie", "Ines", "Peaches", "Bonnie" }
local NAMES_M = { "Dre", "Tony", "Mateo", "Kyle", "Ray", "Curtis", "Javi", "Donnie", "Marcus", "Earl", "Nico", "Travis", "Leon",
    "Hector", "Wes", "Dale", "Andre", "Pauly", "Cody", "Ramon", "Scooter", "Vince", "Otis", "Felix", "Jamal", "Rusty", "Benny",
    "Luis", "Gator", "Hank" }
local NICKS = { "Big %s", "Lil %s", "Crazy %s", "Slim %s", "Lucky %s", "Uncle %s", "Two-Time %s", "Sunny %s", "Quiet %s", "Motel %s" }
local TEMPERS = { "hothead", "schemer", "coward" }

local PEOPLE_BYTES = 56000 -- VISE allows a script 64 KiB, and the phone's data needs some of it
local BURNED_MAX = 20
local VOICES = { "plain", "plain", "polite", "nervous", "party" }

local DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local digit_value = {}
for i = 1, 64 do
    digit_value[string.byte(DIGITS, i)] = i - 1
end

-- Look items are 16 hex digits each. Packed into 11 characters they take a third less room.
local function pack_item(item)
    local high, low = tonumber(string.sub(item, 3, 10), 16) or 0, tonumber(string.sub(item, 11, 18), 16) or 0
    local out = {}
    for i = 11, 1, -1 do
        local d = low % 64
        out[i] = string.sub(DIGITS, d + 1, d + 1)
        low = math.floor(low / 64) + (high % 64) * 67108864
        high = math.floor(high / 64)
    end
    return table.concat(out)
end

local function unpack_item(text)
    local high, low = 0, 0
    for i = 1, 11 do
        local d = digit_value[string.byte(text, i)]
        if d == nil then
            return nil
        end
        low = low * 64 + d
        high = high * 64 + math.floor(low / 4294967296)
        low %= 4294967296
    end
    return string.format("0x%08X%08X", high % 4294967296, low)
end

local function clean(text)
    return (string.gsub(tostring(text), "[;%c]", " "))
end

local function encode_person(p)
    local look = "-"
    if p.look ~= nil then
        local packed = {}
        for _, item in p.look.items do
            table.insert(packed, pack_item(item))
        end
        look = string.format("%d:%s", p.look.outfit, table.concat(packed))
    end
    return table.concat({ p.id, clean(p.name), if p.female then "f" else "m", p.model, table.concat(p.likes, ","), p.budget, p.voice,
        p.lean, p.temper, math.floor(p.trust), p.deals, if p.burned then 1 else 0, p.last, p.past, clean(p.past_goods), look,
        if p.rival then people.pack_rival(p.rival) else nil }, ";")
end

local function decode_person(text)
    local f = if type(text) == "string" then string.split(text, ";") else {}
    if #f ~= 16 and #f ~= 17 then -- 17 with a rival's record, from 0.3.0 on
        return nil
    end
    local function num(i, hi)
        return math.clamp(math.floor(tonumber(f[i]) or 0), 0, hi)
    end
    local p = { id = num(1, 1e9), name = f[2], female = f[3] == "f", model = f[4], likes = {}, budget = math.clamp(num(6, 3), 1, 3),
        voice = if LINES["order_" .. f[7]] then f[7] else "plain", lean = if CHANCES[f[8]] then f[8] else "good",
        temper = if table.find(TEMPERS, f[9]) then f[9] else TEMPERS[1], trust = num(10, 100), deals = num(11, 1e9), burned = f[12] == "1",
        last = num(13, 1e9), past = f[14], past_goods = f[15], look = nil }
    for id in string.gmatch(f[5], "%a+") do
        if product_by_id[id] then
            table.insert(p.likes, id)
        end
    end
    if p.id == 0 or p.name == "" or p.model == "" or #p.likes == 0 then
        return nil
    end
    local outfit, packed = string.match(f[16], "^(%d+):([%w_%-]+)$")
    if outfit and #packed % 11 == 0 then
        local items = {}
        for i = 1, #packed, 11 do
            local item = unpack_item(string.sub(packed, i, i + 10))
            if item then
                table.insert(items, item)
            end
        end
        p.look = { model = p.model, outfit = tonumber(outfit), items = items }
    end
    if f[17] then
        p.rival = people.read_rival(f[17])
    end
    return p
end

local function new_name(female)
    local name = "Nobody"
    for try = 1, 20 do
        name = pick(if female then NAMES_F else NAMES_M)
        if chance(if try < 6 then 0.35 else 0.9) then
            name = string.gsub(pick(NICKS), "%%s", name)
        end
        local taken = false
        for _, p in people.list do
            taken = taken or p.name == name
        end
        if not taken then
            return name
        end
    end
    return name .. " " .. pick({ "B", "G", "K", "M", "R", "T", "V", "Z" })
end

-- Somebody nobody has met yet. They know you sell the first thing they like.
local function new_person(likes_first)
    local model = pick(MODELS)
    local female = string.sub(model, 3, 3) == "f"
    local likes = { likes_first }
    for _ = 1, math.floor(between(0, 3)) do
        local id = pick(PRODUCTS).id
        if not table.find(likes, id) then
            table.insert(likes, id)
        end
    end
    return { id = 0, name = new_name(female), female = female, model = model, likes = likes, budget = pick({ 1, 2, 2, 3 }),
        voice = pick(VOICES), lean = "good", temper = pick(TEMPERS), trust = 10, deals = 0, burned = false, last = people.turn,
        past = "", past_goods = "", look = nil }
end

-- What a rival is to you: rank 1 to 5, fights they won and lost, how much they hate you,
-- how often you met them as a rival, whether they came back from the dead, a street name,
-- and whether they are after you (active), done with you, quiet or dead.
function people.pack_rival(v)
    return table.concat({ v.rank, v.won, v.lost, math.floor(v.hate), v.met, if v.back then 1 else 0, v.state, clean(v.street) }, ",")
end
function people.read_rival(text)
    local f = string.split(text, ",")
    if #f ~= 8 then
        return nil
    end
    local function num(i, lo, hi)
        return math.clamp(math.floor(tonumber(f[i]) or 0), lo, hi)
    end
    return { rank = num(1, 1, 5), won = num(2, 0, 999), lost = num(3, 0, 999), hate = num(4, 0, 100), met = num(5, 0, 999), back = f[6] == "1",
        state = if f[7] == "active" or f[7] == "done" or f[7] == "quiet" then f[7] else "dead", street = f[8] }
end

local function after_you(p)
    return p.rival ~= nil and p.rival.state == "active"
end

-- Keeps a person from now on, with what just happened.
local function remember(p, past, goods)
    if p.id == 0 then
        p.id = people.next_id
        people.next_id += 1
        table.insert(people.list, p)
        log(string.format("new person %d: %s (%s, %s)", p.id, p.name, p.lean, p.temper))
    end
    p.past, p.past_goods, p.last = past, goods, people.turn
    people.dirty = true
end

local function forget(p)
    local at = table.find(people.list, p)
    if at then
        table.remove(people.list, at)
        people.dirty = true
    end
end

-- They don't deal with you any more, but they don't forget either.
local function burn(p, past, goods)
    remember(p, past, goods)
    p.burned = true
end

-- Something a contact didn't like. Strangers just leave.
local function annoy(p, n, past)
    if p.id > 0 and not after_you(p) then
        p.trust = math.clamp(p.trust + n, 0, 100)
        remember(p, past, "")
    end
end

-- Lets contacts drift off, and the least important go when there are too many.
local function tidy_people(keep)
    local burned = 0
    for i = #people.list, 1, -1 do
        local p = people.list[i]
        if p.burned then
            burned += if after_you(p) then 0 else 1
        elseif p ~= keep and p.trust < 60 and people.turn - p.last > DRIFT_ORDERS then
            log(p.name .. " drifted off")
            table.remove(people.list, i)
            people.dirty = true
        end
    end
    local room = if keep.id > 0 then PEOPLE_MAX else PEOPLE_MAX - 1 -- somebody new may be kept after this
    while #people.list > 0 and (#people.list > room or burned > BURNED_MAX) do
        local worst, score = nil, math.huge
        for i, p in people.list do
            -- With too many dead numbers, the oldest of those goes. Otherwise whoever matters least.
            local value = if burned > BURNED_MAX then (if p.burned then p.last else math.huge) else p.last + p.trust * 2
            if p ~= keep and value < score and not after_you(p) then
                worst, score = i, value
            end
        end
        if worst == nil then
            break
        end
        if people.list[worst].burned then
            burned -= 1
        end
        table.remove(people.list, worst)
        people.dirty = true
    end
end

local PAST_TEXT = { sold = "Bought %s", short = "Shorted you on %s", leaned = "You made them pay up for %s", stood = "You stood them up", walked = "You walked away",
    warned = "Ran from the cops", robbed = "Robbed you", refused = "Tried to rob you", beaten = "You beat them", killed = "You put them down", peace = "You two made peace", paid = "Paid you to stay away",
    bust = "Was a cop", spotted = "You spotted a cop" }
local function past_text(p)
    return (string.gsub(PAST_TEXT[p.past] or "", "%%s", (string.gsub(p.past_goods, "%%", ""))))
end

-- For the phone: people you have sold to, most trusted first, dead numbers last.
local function contacts(most)
    local out = {}
    for _, p in people.list do
        if p.deals > 0 then
            table.insert(out, p)
        end
    end
    table.sort(out, function(a, b)
        if a.burned ~= b.burned then
            return b.burned
        elseif math.floor(a.trust) ~= math.floor(b.trust) then
            return a.trust > b.trust
        end
        return a.id < b.id
    end)
    while #out > most do
        table.remove(out)
    end
    return out
end

-- burner.json holds people = { [tag] = { used, turn, list } }, one entry per playthrough.
local function all_people()
    local ok, all = pcall(vise.storage.get, "people")
    return if ok and type(all) == "table" then all else {}
end

local function size_of(entry)
    local n = 60
    for _, text in (if type(entry) == "table" and type(entry.list) == "table" then entry.list else {}) do
        n += #tostring(text) + 4
    end
    return n
end

local function save_people()
    if not people.dirty or save_generation == nil or S.tag == nil then
        return
    end
    local all, used = all_people(), 0
    for _, entry in all do
        used = math.max(used, if type(entry) == "table" then tonumber(entry.used) or 0 else 0)
    end
    local mine = { used = used, turn = people.turn, list = {} }
    if all[S.tag] == nil or all[S.tag].used ~= used then
        mine.used = used + 1 -- playthroughs are numbered by when they were last played
    end
    -- The people who matter most come first, in case there is no room for all.
    local sorted = table.clone(people.list)
    table.sort(sorted, function(a, b)
        local x = a.last + a.trust * 2 + (if after_you(a) then 1000 else 0)
        local y = b.last + b.trust * 2 + (if after_you(b) then 1000 else 0)
        return if x ~= y then x > y else a.id < b.id
    end)
    local bytes = 60
    for _, p in sorted do
        local text = encode_person(p)
        bytes += #text + 4
        if bytes > PEOPLE_BYTES then
            log("no room to keep everybody")
            break
        end
        table.insert(mine.list, text)
    end
    all[S.tag] = mine
    -- Other playthroughs stay as long as there is room, the latest ones first.
    while true do
        local total, oldest, oldest_used = 0, nil, math.huge
        for tag, entry in all do
            total += size_of(entry)
            local at = if type(entry) == "table" then tonumber(entry.used) or 0 else 0
            if tag ~= S.tag and at < oldest_used then
                oldest, oldest_used = tag, at
            end
        end
        if oldest == nil or total <= PEOPLE_BYTES then
            break
        end
        all[oldest] = nil
        log("people of an older playthrough were let go to make room")
    end
    local ok, kept = pcall(vise.storage.set, "people", all)
    if ok and kept == true then
        people.dirty = false
    else
        log("people not kept: " .. tostring(kept))
    end
end

-- Called after a story save was loaded: S is that save's data.
local function load_people()
    people.list, people.turn, people.next_id, people.last, people.dirty = {}, 0, 1, nil, false
    if save_generation == nil then
        return
    end
    local entry = if S.tag then all_people()[S.tag] else nil
    if type(entry) == "table" and type(entry.list) == "table" then
        people.turn = math.max(0, tonumber(entry.turn) or 0)
        for _, text in entry.list do
            local p = decode_person(text)
            if p ~= nil then
                table.insert(people.list, p)
                people.next_id = math.max(people.next_id, p.id + 1)
            end
        end
    end
    if S.tag == nil then
        local number = (tonumber(vise.storage.get("playthroughs")) or 0) + 1
        pcall(vise.storage.set, "playthroughs", number)
        S.tag = string.format("p%dx%04x", number, math.floor(rand() * 65535))
        for _, old in S.moved or {} do
            local c = OLD_CLIENTS[old.index]
            local p = new_person(c[2][1])
            p.name, p.model, p.likes, p.female = c[1], c[3], table.clone(c[2]), string.sub(c[3], 3, 3) == "f"
            p.trust, p.deals = old.trust, old.deals
            remember(p, "", "")
            p.burned = old.burned
        end
    end
end

people.models = MODELS
people.new_name, people.new, people.remember, people.forget, people.burn, people.annoy = new_name, new_person, remember, forget, burn, annoy
people.tidy, people.past_text, people.contacts, people.save, people.load = tidy_people, past_text, contacts, save_people, load_people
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
    local ok, id = pcall(vise.gameui.notice, "card", who, text, picture_key, MESSAGE_S)
    if not ok or type(id) ~= "number" then
        pcall(vise.gameui.notice, "tip", "", who .. ": " .. text, nil, MESSAGE_S)
    end
end

-- A short line about what is going on, not spoken by anyone.
local function note(text)
    shown += 1
    say(text)
    if type(vise.gameui) == "table" and vise.gameui.available() then
        pcall(vise.gameui.notice, "tip", "", text, nil, NOTE_S)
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

-- One short line in the game's own toast, for cash coming in or going out.
local function cash_notice(amount, who)
    if not CASH_NOTICE or type(vise.gameui) ~= "table" or not vise.gameui.available() then
        return
    end
    local text = string.format("%s$%d %s", if amount < 0 then "-" else "+", math.abs(amount), who)
    local ok, id = pcall(vise.gameui.notice, "toast", "", text, nil, CASH_S)
    if not ok or type(id) ~= "number" then
        pcall(vise.gameui.notice, "tip", "", text, nil, CASH_S)
    end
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
-- Looks: remember how somebody looks, and make a new person look like that
-- ========================================================================
-- A copied look is a list of items: clothes, but also head, skin, hair and teeth.
-- Both jobs run in small steps. step(dt) returns nil while busy, then "done" or "failed".
local Look = {}
do
local NO_ITEM = "0x0000000000000000"
local NO_ID = string.rep("\0", 16)
local ITEMS_PER_STEP = 10
local MOST_ITEMS = 96

local function free_collection(job)
    if job.coll ~= nil then
        ask("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", job.coll)
        job.coll = nil
    end
end

local function stop_look(job)
    free_collection(job)
    if job.request ~= nil then
        ask("MISC::_RELEASE_OUTFIT_REQUEST", "h->", job.request)
        job.request = nil
    end
end

-- Reads a person's look. The result is in job.look: { model, outfit, items }.
local function read_look(ped)
    return { ped = ped, items = {}, at = 0, age = 0 }
end

local function step_read(job)
    if ask("ENTITY::DOES_ENTITY_EXIST", "h->b", job.ped) ~= true then
        stop_look(job)
        job.why = "they left"
        return "failed"
    end
    if job.coll == nil then
        job.coll = ask("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
        if type(job.coll) ~= "number" or ask("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", job.ped, job.coll) ~= true then
            stop_look(job)
            job.why = "the look could not be copied"
            return "failed"
        end
    end
    for _ = 1, ITEMS_PER_STEP do
        local item = ask("VISE::_GET_OUTFIT_COLLECTION_ITEM", "i32,i32->u64", job.coll, job.at)
        if type(item) ~= "string" or item == NO_ITEM or job.at >= MOST_ITEMS then
            stop_look(job)
            if #job.items == 0 then
                job.why = "the look is empty"
                return "failed"
            end
            job.look = {
                model = ask("ENTITY::GET_ENTITY_MODEL", "h->u64", job.ped),
                outfit = ask("PED::_GET_EQUIPPED_OUTFIT_FOR_PED", "h->u32", job.ped) or 0,
                items = job.items,
            }
            return "done"
        end
        table.insert(job.items, item)
        job.at += 1
    end
    return nil
end

-- How many items two looks share, and how many the bigger one has.
local function compare_looks(a, b)
    local left, same = {}, 0
    for _, item in a do
        left[item] = (left[item] or 0) + 1
    end
    for _, item in b do
        if (left[item] or 0) > 0 then
            left[item] -= 1
            same += 1
        end
    end
    return same, math.max(#a, #b)
end

-- Gives a person a remembered look. job.same of job.of items match at the end;
-- job.before is how many matched before anything was changed.
local function wear_look(ped, look)
    return { ped = ped, want = look, stage = "look", age = 0, at = 1, refused = 0, reader = read_look(ped) }
end

local function step_wear(job, dt)
    job.age += dt
    local function fail(why)
        stop_look(job.reader)
        stop_look(job)
        job.why = why
        return "failed"
    end
    if ask("ENTITY::DOES_ENTITY_EXIST", "h->b", job.ped) ~= true then
        return fail("they left")
    elseif job.age > 12 then
        return fail("it took too long at: " .. job.stage)
    end
    if job.stage == "look" or job.stage == "check" then
        if job.stage == "check" and job.age < job.check_at then
            return nil
        end
        local done = step_read(job.reader)
        if done == nil then
            return nil
        elseif done == "failed" then
            return fail(job.reader.why)
        end
        job.same, job.of = compare_looks(job.want.items, job.reader.items)
        job.before = job.before or job.same
        if job.same == job.of then
            stop_look(job)
            return "done"
        elseif job.stage == "check" then
            return fail(string.format("only %d of %d pieces match", job.same, job.of))
        end
        -- Ask the game to load the clothes of that outfit. It may not need to.
        local request = ask("VISE::_REQUEST_MODEL_OUTFIT", "u64,u32->h", job.want.model, job.want.outfit)
        job.request = if type(request) == "string" and request ~= NO_ID then request else nil
        job.stage, job.asked = "load", job.age
    elseif job.stage == "load" then
        if job.request ~= nil and ask("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", job.request) ~= true and job.age - job.asked < 6 then
            return nil
        end
        job.coll = ask("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
        if type(job.coll) ~= "number" then
            job.coll = nil
            return fail("no outfit collection")
        end
        job.stage = "fill"
    elseif job.stage == "fill" then
        for _ = 1, ITEMS_PER_STEP do
            local item = job.want.items[job.at]
            if item == nil then
                break
            end
            if ask("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", job.coll, item) ~= true then
                job.refused += 1
            end
            job.at += 1
        end
        if job.want.items[job.at] ~= nil then
            return nil
        end
        -- Never dress anybody in half a look: without its head piece a person has no head.
        if job.refused > 0 then
            return fail(string.format("%d of %d pieces were refused", job.refused, #job.want.items))
        elseif ask("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", job.coll) ~= true then
            return fail("the game refused to load the look")
        end
        job.stage = "dress"
    elseif job.stage == "dress" then
        local ready = job.ready or ask("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", job.coll)
        if type(ready) ~= "string" or ready == NO_ID then
            return nil
        end
        job.ready = ready
        if ask("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", ready) ~= true then
            return nil
        end
        ask("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", job.ped, ready, false)
        job.stage, job.check_at, job.reader = "check", job.age + 1, read_look(job.ped)
    end
    return nil
end
Look.stop, Look.read, Look.step_read, Look.wear, Look.step_wear = stop_look, read_look, step_read, wear_look, step_wear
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

-- Everything the player owns is a tree of items, each with its own id. Root 0 is
-- what they have on them: the bag is in there, and the drugs are in the bag. The
-- other roots are stashes and vehicles, so this never looks at those.
-- An answer about a child starts with its id (16 bytes) and its item (4).
local Drugs = {} -- search, step_search, count, remove
do
local NO_ITEM_ID = string.rep("\0", 16)
local REMOVE_DEFAULT = 0xF77DE93D -- REMOVE_REASON_DEFAULT

local function id_buffer(id)
    local b = buffer.create(16)
    buffer.writestring(b, 0, id, 16)
    return b
end

local function new_id_search(inv, list)
    local want, left = {}, 0
    for _, entry in list do
        if entry.inv == inv then
            entry.ids = {}
            want[entry.hash] = entry
            left += entry.count
        end
    end
    local out = buffer.create(256)
    ask("INVENTORY::_INVENTORY_FIND_GUID_AT_SLOT", "i32,i32,buf->b", inv, 0, out)
    local root = buffer.readstring(out, 0, 16)
    return { inv = inv, want = want, left = left, looked = 0, todo = if root ~= NO_ITEM_ID then { { id = root, at = 0, depth = 1 } } else {} }
end

-- Looks at a few items. True once every drug is found or there is nothing left to look at.
local function step_id_search(search, budget)
    for _ = 1, budget do
        local parent = search.todo[1]
        if parent == nil or search.left <= 0 or search.looked > 3000 then
            return true
        end
        local out = buffer.create(256)
        local ok = ask("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD", "i32,buf,i32,buf->b", search.inv, id_buffer(parent.id), parent.at, out)
        local id = buffer.readstring(out, 0, 16)
        if ok ~= true or id == NO_ITEM_ID then
            table.remove(search.todo, 1)
        else
            parent.at += 1
            search.looked += 1
            local entry = search.want[buffer.readu32(out, 16)]
            if entry ~= nil then
                local n = ask("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_GUID", "i32,buf,b->i64", search.inv, id_buffer(id), true)
                table.insert(entry.ids, id)
                search.left -= if type(n) == "number" then n else 1
            elseif parent.depth < 6 then
                table.insert(search.todo, { id = id, at = 0, depth = parent.depth + 1 })
            end
        end
    end
    return false
end

-- How many of a drug are left. By id, so a bag taken off halfway does not look empty.
local function count_entry(entry)
    if entry.ids == nil or #entry.ids == 0 then
        return count_item(entry.inv, entry.hash)
    end
    local total = 0
    for _, id in entry.ids do
        local n = ask("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_GUID", "i32,buf,b->i64", entry.inv, id_buffer(id), true)
        if type(n) ~= "number" then
            return entry.count
        end
        total += math.max(0, n)
    end
    return math.min(total, entry.count)
end

-- Takes one stack of drugs off the player. The inventory's own remove call refuses
-- drugs; the weapon one takes any item by id, and was confirmed in the game.
local function remove_entry(entry)
    for _, id in entry.ids do
        local n = ask("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_GUID", "i32,buf,b->i64", entry.inv, id_buffer(id), true)
        if type(n) == "number" and n > 0 then
            local answer = ask("WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID", "h,buf,u32->i32", P.ped, id_buffer(id), REMOVE_DEFAULT)
            log(string.format("remove %s x%d from the bag: answer %s", entry.key, n, tostring(answer)))
            return answer ~= nil
        end
    end
    log("remove " .. entry.key .. ": no item id found")
    return false
end

Drugs.search, Drugs.step_search, Drugs.count, Drugs.remove = new_id_search, step_id_search, count_entry, remove_entry
end

-- Moving drugs out of the bag. Whole stacks are moved, and only what the bag
-- really lost is credited. When nothing leaves the bag, the stack is credited once
-- and remembered, so loading again cannot copy it.
local loader = nil
local loader_hint = false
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
    loader = { list = found, at = 1, units = 0, waited = 0, asked = false, kept = false, removed = 0 }
    local mine = ask("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", P.ped)
    if type(mine) == "number" then
        loader.search = Drugs.search(mine, found)
    end
    say("Moving it out of the bag")
end

local function finish_load()
    local units, kept, removed = loader.units, loader.kept, loader.removed
    loader = nil
    save()
    look_in_bag(false)
    if units > 0 then
        note(string.format("Loaded %d units for the street.", units))
        if not loader_hint then
            loader_hint = true
            note("Hold L2 near anybody and press Triangle to offer them some.")
        end
        if kept then
            note("They're still in the bag too. Press Ditch bag in Burner to get rid of it.")
        end
    elseif removed > 0 then
        say("Cleared out what you had already loaded")
    else
        say("Already loaded. Ditch bag gets rid of it")
    end
end

local function step_load(dt)
    if loader.search ~= nil then
        if Drugs.step_search(loader.search, 12) then
            log(string.format("bag: %d items looked at, %d drugs without an id", loader.search.looked, math.max(0, loader.search.left)))
            loader.search = nil
        end
        return
    end
    local entry = loader.list[loader.at]
    if entry == nil then
        finish_load()
        return
    elseif entry.count == 0 then
        loader.at += 1
        return
    end
    local now = Drugs.count(entry)
    if now < entry.count then
        if not entry.asked then
            -- It went away before anything was asked of the game: the bag was taken off.
            log(entry.key .. " left before it was loaded")
            entry.count = now
            return
        end
        loader.removed += entry.count - now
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
        local asked = if entry.ids ~= nil then Drugs.remove(entry) else remove_item(entry.inv, entry.hash, entry.key)
        entry.asked = entry.asked or asked
        if not asked then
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

-- Getting rid of the whole bag, for when the game did not give up its contents.
-- Only offered once every drug in it is loaded, and asks for a second press.
local function can_ditch()
    return cannot_remove and loader == nil and ditch == nil and bag.items == 0 and bag.held > 0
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
    cash_notice(-cost, "to the plug")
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

-- For somebody new. Once you have regulars, most orders are safe, so the strangers
-- in between carry more of the risk.
local function roll_kind(trust, walkup, qty, regulars)
    local risk = math.min(regulars, 8) / 8
    local bad = 1 - trust / 100 * 0.85
    local w = {
        good = CHANCES.good,
        cheap = CHANCES.cheap * (0.5 + bad / 2),
        short = CHANCES.short * bad,
        robber = CHANCES.robber * bad * (if walkup then 1.4 else 1) * (1 + qty * 0.05) * (1 + risk),
        cop = CHANCES.cop * bad * (1 + S.heat / 25) * (1 + 1.6 * risk),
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

-- What somebody you know is up to this time. Trust keeps shady people honest, and
-- somebody who has had enough of you can turn. Undercovers never change.
local function person_kind(p)
    if p.lean == "cop" then
        return "cop"
    end
    local bad = 1 - p.trust / 100 * 0.85
    if p.trust < 8 and CHANCES.robber > 0 and chance(0.25) then
        return "robber"
    end
    local odds = if p.lean == "robber" then 0.3 * bad elseif p.lean == "short" then 0.6 * bad elseif p.lean == "cheap" then 0.8 else 1
    return if chance(odds) then p.lean else "good"
end

-- Somebody who pays the first time may still not be honest.
local function hidden_lean(kind)
    if kind ~= "good" then
        return kind
    end
    local total = CHANCES.good + CHANCES.cheap + CHANCES.short + CHANCES.robber
    local at = rand() * total
    for _, lean in { "cheap", "short", "robber" } do
        at -= CHANCES[lean] * 0.6
        if at < 0 then
            return lean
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

local function order_line(kind, items, voice)
    local key = if kind == "cop" then "order_cop" elseif kind == "robber" then "order_robber" elseif kind == "cheap" then "order_cheap"
        elseif voice ~= "plain" then "order_" .. voice else "order"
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
-- Behind the camera first, so nobody is seen appearing.
local Deal = {} -- how people turn up, and deals that go differently
function Deal.behind()
    local ok, _, _, heading = pcall(vise.native.call, "CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
    if ok and type(heading) == "number" and heading == heading then
        return heading - math.pi / 2 + between(-0.4, 0.4)
    end
    return rand() * math.pi * 2
end

local function near_player(radius)
    local inside = ask("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", P.ped) or 0
    local start = Deal.behind()
    for i = 0, 11 do
        local angle = start + (if i % 2 == 0 then 1 else -1) * math.ceil(i / 2) * math.pi / 6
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

local function make_order(walkup, wanted)
    local p = wanted
    local known = {}
    if p == nil then
        for _, q in people.list do
            if not q.burned and #in_stock(q.likes) > 0 then
                table.insert(known, q)
            end
        end
        local new = if walkup then NEW_WALKUP_CHANCE elseif #known < 4 then math.max(NEW_CHANCE, 0.7) else NEW_CHANCE
        if #known > 0 and not chance(new) then
            p = pick(known)
            if p == people.last and #known > 1 then
                p = pick(known)
            end
        end
    end
    local is_new = p == nil or p.id == 0
    if p == nil then
        local stocked = in_stock(all_ids())
        if #stocked == 0 then
            return nil
        end
        p = people.new(pick(stocked))
    end
    local choices = in_stock(p.likes)
    if #choices == 0 then
        return nil
    end
    local product = pick(choices)
    local trust = p.trust
    people.turn += 1
    people.last = p
    people.tidy(p)
    local most = math.max(1, (if walkup then 2 else 2 + 2 * level()) + (p.budget - 2) * (if walkup then 1 else 2))
    local qty = math.max(1, math.floor(between(1, most + 1)))
    local kind = if is_new then roll_kind(trust, walkup, qty, #known) else person_kind(p)
    if is_new then
        p.lean = hidden_lean(kind)
    end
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
        client = p, name = if p.id > 0 then p.name elseif walkup then "Stranger" else "Unknown number", model = p.model,
        kind = kind, items = items, qty = qty, walkup = walkup, left = 75, accepted = false,
    }
    local factor = between(OFFER[kind][1], OFFER[kind][2])
    if kind == "good" and trust > 60 then
        factor += between(0, 0.2) -- regulars tip, so a high offer alone proves nothing
    end
    if kind == "good" then
        factor += (p.budget - 2) * 0.05
    end
    o.offer = round5(order_fair(o) * factor)
    o.text = order_line(kind, items, p.voice)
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

local function new_order(person)
    local o = make_order(false, person)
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

local function trust_change(p, n)
    p.trust = math.clamp(p.trust + n, 0, 100)
    people.dirty = true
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

-- One step of remembering how the client looks, or of giving them their own look back.
local looks = { ok = true, misses = 0 }
local function stop_meet_look()
    if meet ~= nil and meet.look ~= nil then
        if meet.look.job.reader ~= nil then
            Look.stop(meet.look.job.reader)
        end
        Look.stop(meet.look.job)
        meet.look = nil
    end
end

local function step_meet_look(dt)
    local l = meet.look
    if l.reading then
        local done = Look.step_read(l.job)
        if done ~= nil then
            meet.look = nil
            if done == "done" and type(l.job.look.model) == "string" then
                local p = meet.order.client
                p.look, p.model = l.job.look, l.job.look.model
                people.dirty = true
                log(string.format("look: remembered, %d pieces, outfit %08X", #l.job.look.items, l.job.look.outfit))
            else
                log("look: not remembered, " .. tostring(l.job.why))
            end
        end
        return
    end
    local done = Look.step_wear(l.job, dt)
    if done == nil then
        return
    end
    meet.look = nil
    if done == "done" then
        looks.misses = 0
        log(string.format("look: %s is back looking the same, %d pieces, %.1f s", meet.order.name, l.job.of, l.job.age))
    else
        looks.misses += 1
        log(string.format("look: %s does not look the same: %s", meet.order.name, tostring(l.job.why)))
        if looks.misses >= 4 then
            looks.ok = false
            log("look: switched off until the game restarts, it keeps failing")
        end
    end
end

-- Lets the client walk off and hands the ped back to the game.
local Anim = {} -- see "Animations" below
local function let_go(how)
    local ped = meet.ped
    stop_meet_look()
    if meet.car ~= nil then
        Deal.leave(how)
        return
    end
    if ped ~= nil and not ped_gone(ped) then
        if ped_down(ped, meet.ignore or false_alarms(ped)) then
            cast:release(ped)
            return
        end
        local function go()
            if how == "flee" then
                NpcDirector.set_flee_from_player(ped, P.ped)
            else
                NpcDirector.clear_tasks(ped)
                NpcDirector.set_ambient_wander(ped)
            end
        end
        if not Anim.after(ped, go) then
            go()
        end
        cast:release(ped)
    end
end

local Rivals = {} -- see "Rivals" below
local function end_meet(how)
    close_menu()
    let_go(how)
    Rivals.scatter()
    local ended = meet.order
    meet = nil
    clear_route()
    if order ~= nil and order ~= ended then
        -- This was somebody else. The order you accepted is still on.
        if order.accepted then
            set_route()
        end
    elseif order ~= nil then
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
    local p = o.client
    trust_change(p, 6)
    p.deals += 1
    if p.id == 0 then
        o.saved = true
    end
    people.remember(p, "sold", goods_text(o.items))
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
    if o.rival ~= nil and o.rival ~= "cop" then
        Rivals.greet(o)
        return
    end
    set_stage("deal", 60)
    clear_route()
    meet.ignore = false_alarms(meet.ped)
    if not meet.window then
        NpcDirector.clear_tasks(meet.ped)
        ask("TASK::TASK_TURN_PED_TO_FACE_ENTITY", "h,h,i32,f32,f32,f32->", meet.ped, P.ped, 1500, 0, 0, 0)
    end
    -- Somebody you know brings up last time. Shady kinds keep their own lines: those are the tell.
    local p, line = o.client, nil
    local back = LINES["back_" .. p.past]
    if p.id > 0 and back ~= nil and (o.kind == "good" or o.kind == "short") and chance(0.7) then
        line = string.gsub(pick(back), "%%s", (string.gsub(p.past_goods, "%%", "")))
    end
    local scene = Deal.pick(o)
    if scene ~= nil then
        line = pick(LINES["scene_" .. scene])
    end
    card(o.name, line or pick(LINES["hello_" .. o.kind] or (if meet.offered then LINES.offer_yes else LINES.hello)))
    if p.look == nil and SAME_LOOKS and looks.ok then
        stop_meet_look()
        meet.look = { job = Look.read(meet.ped), reading = true }
    end
    if scene ~= nil then
        Deal.begin[scene](o)
    else
        show_deal_menu()
    end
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

-- The undercover arrests like the game's own police: they count as police, may
-- arrest, and carry out the game's arrest order instead of a fight order.
local COP_GROUP = 0xA49E591C
local CAN_ARREST = 13 -- combat attribute
local function order_arrest()
    ask("TASK::TASK_ARREST_PED", "h,h->", meet.ped, P.ped)
end

local function start_arrest()
    local ped = meet.ped
    ask("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, COP_GROUP)
    ask("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, CAN_ARREST, true)
    ask("LAW::_SET_CAN_LAW_ARREST_PED", "h,b->", P.ped, true)
    NpcDirector.clear_tasks(ped)
    order_arrest()
    meet.arrest = { state = "ordered", clock = 0, idle = 0, orders = 1, age = 0 }
end

-- The arrest order does nothing to somebody who was a passer-by (seen in the game),
-- so when it does not take quickly they run after the player themselves and grab
-- them with their bare hands. A shove or a punch starts that at once. Both orders
-- are ones the game is known to carry out, and they are given again if she stands still.
local function go_after(a, ped, how)
    a.state, a.still = how, 0
    if how == "chase" then
        ask("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, P.ped, -1, 1.2, 3.0)
    else
        NpcDirector.set_combat_target(ped, P.ped)
    end
end

local function step_arrest(dt, away)
    local a, ped = meet.arrest, meet.ped
    a.age += dt
    a.clock += dt
    if a.age < 3 then
        a.level = math.max(a.level or 0, P.wanted) -- the stars the bust itself gave
    elseif a.state ~= "fight" and P.wanted > a.level then
        -- The player is making it worse. Other police stop asking nicely too.
        a.state = "fight"
        log("undercover: player escalated, fighting")
        arm(ped)
    end
    if a.state == "fight" or a.state == "gave_up" then
        return
    end
    if a.state ~= "arresting" and a.state ~= "grab" and a.age > 1
        and (ask("PED::IS_PED_RAGDOLL", "h->b", ped) == true or ask("PED::IS_PED_IN_MELEE_COMBAT", "h->b", ped) == true) then
        log("undercover: shoved or hit, going for the player")
        a.shoved = true
        NpcDirector.clear_tasks(ped)
        go_after(a, ped, "grab")
        return
    end
    if a.clock < 1 then
        return
    end
    a.clock = 0
    if ask("TASK::_IS_PED_ARRESTING_ANY_PED", "h->b", ped) == true then
        if a.state ~= "arresting" then
            log(string.format("undercover: arresting, %.0f m away", away))
        end
        a.state, a.idle = "arresting", 0
        return
    end
    if a.state == "ordered" or a.state == "arresting" then
        a.state = "ordered"
        a.idle += 1
        if a.idle >= 2 then
            log("undercover: arrest order ignored, running after the player")
            NpcDirector.clear_tasks(ped)
            go_after(a, ped, "chase")
            card(meet.order.name, pick(LINES.cop_chase))
        end
        return
    end
    if a.state == "chase" and away < 2.5 then
        log("undercover: caught up, grabbing the player")
        go_after(a, ped, "grab")
        return
    end
    -- Nobody may just stand there: the order is given again, then the other one.
    local speed = ask("ENTITY::GET_ENTITY_SPEED", "h->f32", ped) or 1
    a.still = if speed < 0.3 and away > 2.5 then a.still + 1 else 0
    if a.still >= 3 then
        a.stuck = (a.stuck or 0) + 1
        log(string.format("undercover: standing still %.0f m away while on %s, try %d", away, a.state, a.stuck))
        if a.stuck > 4 then
            a.state = "gave_up"
            NpcDirector.set_ambient_wander(ped)
            return
        end
        NpcDirector.clear_tasks(ped)
        go_after(a, ped, if a.state == "chase" then "grab" else "chase")
    end
end

local function start_chase(o, taken)
    meet.taken = taken
    S.robbed += 1
    people.burn(o.client, "robbed", goods_text(taken))
    NpcDirector.set_flee_from_player(meet.ped, P.ped)
    set_stage("chase", 90)
    note(string.format("%s ran off with %s. Take it back!", o.name, goods_text(taken)))
    save()
end

-- Somebody paid too little. Ask for the rest, scare it out of them, take some of the
-- goods back or let it go. A gun pointed at them or a good shove works as well as the
-- button. Most have the money on them; some really don't. They may run or swing at you,
-- and then it is in their pockets once they are down.
local Short = (function()
local M = { actions = {} }
local ODDS = { word = 0.4, take = 0.7, button = 0.6, weapon = 0.8, shove = 0.75, gun = 0.92 }
local NERVE = { coward = 0.2, hothead = -0.15 }

local function armed(kinds)
    return ask("WEAPON::IS_PED_ARMED", "h,i32->b", P.ped, kinds) == true
end

local function gun_on(ped)
    if not armed(6) then
        return false
    end
    for _, native in { "PLAYER::GET_PLAYER_TARGET_ENTITY", "PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT" } do
        local out = buffer.create(16)
        if ask(native, "i32,buf->b", 0, out) == true and buffer.readstring(out, 0, 16) == ped then
            return true
        end
    end
    return false
end

local function gives_in(how)
    return chance(ODDS[how] + 0.02 * (level() - 1) + (NERVE[meet.order.client.temper] or 0))
end

local function get_cash(amount)
    if amount <= 0 or cash(amount) == nil then
        return 0
    end
    S.earned += amount
    S.xp += 5 + math.floor(amount / 8)
    cash_notice(amount, "from " .. meet.order.client.name)
    return amount
end

-- Goods for money they don't have: their share of what you handed over.
local function get_goods(owed)
    local back, share = {}, owed / meet.order.offer
    for _, item in meet.short.given do
        local n = math.min(item.n, math.ceil(item.n * share - 0.25))
        if n > 0 then
            add_stock(item.id, n)
            table.insert(back, { id = item.id, n = n })
        end
    end
    return back
end

-- What comes out of their pockets, as a line for the player.
local function collect(goods_only)
    local s = meet.short
    local got = if goods_only then 0 else get_cash(if s.has then s.owed else s.pocket)
    if got >= s.owed then
        return string.format("You got the other $%d.", got)
    end
    local back = get_goods(s.owed - got)
    local goods = if #back > 0 then goods_text(back) else nil
    return if got > 0 and goods then string.format("They only had $%d more. You took back %s.", got, goods)
        elseif goods then (if goods_only then "" else "Nothing else in their pockets. ") .. string.format("You took back %s.", goods)
        elseif got > 0 then string.format("They only had $%d more. That's everything.", got)
        else "There was nothing to take."
end

local function settle(goods_only, how)
    local o, s = meet.order, meet.short
    local broke = goods_only or not s.has
    local text = collect(goods_only)
    if not broke and not meet.window then
        if how == "gun" then
            Anim.play(meet.ped, "hands_up", "pay_unwilling")
        else
            Anim.play(meet.ped, if how == "word" then "pay" else "pay_unwilling")
        end
        Anim.play(P.ped, "pocket")
    end
    card(o.name, pick(if broke then LINES.short_back else LINES.short_pays))
    note(text)
    log(string.format("short: settled by %s: %s", how, text))
    if how ~= "word" and how ~= "take" then
        people.remember(o.client, "leaned", goods_text(o.items))
    end
    end_meet(if how == "word" or how == "take" then "walk" else "flee")
end

local function run_off()
    local o, s = meet.order, meet.short
    card(o.name, pick(LINES.short_runs))
    NpcDirector.set_flee_from_player(meet.ped, P.ped)
    set_stage("runner", 90)
    note(string.format("%s is running with your $%d.", o.name, s.owed))
    log("short: running")
end

local function swing()
    card(meet.order.name, pick(LINES.short_fights))
    NpcDirector.set_combat_target(meet.ped, P.ped)
    set_stage("runner", 120)
    log("short: fighting")
end

-- Intimidate always sits on Square.
local function menu()
    local s = meet.short
    open_menu({ if s.talked then { "Take some back", "short_take" } else { string.format("Ask for the other $%d", s.owed), "short_ask" },
        { "Intimidate", "short_scare" }, { "Let it go", "short_slide" } })
end

local function scare(how)
    local o = meet.order
    add_heat(if how == "gun" then 6 else 2)
    log("short: intimidated with " .. how)
    if gives_in(how) then
        trust_change(o.client, -5)
        settle(false, how)
    elseif chance(if o.client.temper == "hothead" then 0.75 else 0.35) then
        swing()
    else
        run_off()
    end
end

function M.start(o, given, paid)
    local owed = o.offer - paid
    local has = chance(0.75)
    set_stage("short", 35)
    meet.short = { owed = owed, given = given, has = has, aim = 0, age = 0,
        pocket = if has or chance(0.5) then 0 else math.min(owed - 5, round5(owed * between(0.2, 0.6))) }
    card(o.name, pick(if has and chance(0.7) then LINES.short else LINES.short_light))
    note(string.format("That's $%d, not $%d. They owe you $%d.", paid, o.offer, owed))
    log(string.format("short: %d of %d paid, %s", paid, o.offer, if has then "has the rest" elseif meet.short.pocket > 0 then "has a little more" else "has nothing more"))
    menu()
    save()
end

M.actions.short_ask = function()
    local s = meet.short
    s.talked = true
    if s.has and gives_in("word") then
        settle(false, "word")
    elseif s.has and chance(0.2) then
        run_off()
    else
        card(meet.order.name, pick(if s.has then LINES.short_refuse else LINES.short_swear))
        menu()
    end
end
M.actions.short_take = function()
    if gives_in("take") then
        settle(true, "take")
    elseif chance(0.5) then
        run_off()
    else
        swing()
    end
end
M.actions.short_scare = function()
    scare(if armed(6) then "gun" elseif armed(1) then "weapon" else "button")
end
M.actions.short_slide = function()
    trust_change(meet.order.client, 15)
    card(meet.order.name, pick(LINES.short_thanks))
    note("You let it go. They'll remember that.")
    end_meet("walk")
end

function M.step(dt, gone, dead, away)
    local o, s, ped = meet.order, meet.short, meet.ped
    s.age += dt
    local down = not gone and ped_down(ped, meet.ignore)
    if down and not s.down then
        s.down = down
        set_stage("runner", 60)
        log("short: down: " .. down)
        note(string.format("%s is down. Walk up and take what's yours.", o.name))
    end
    s.aim = if not gone and not s.down and gun_on(ped) then s.aim + dt else 0
    if s.aim > 0 and not s.hands and not meet.window then
        s.hands = true
        Anim.play(ped, "hands_up", "hands_held")
    end
    if P.dead then
        note(string.format("%s got away owing you $%d.", o.name, s.owed))
        end_meet("walk")
    elseif s.down then
        if away < 5 or (gone and (s.last_away or 99) < 15) then
            note(collect(false))
            people.burn(o.client, if dead then "killed" else "beaten", goods_text(o.items))
            add_heat(if dead then 12 else 5)
            S.xp += 15
            end_meet("keep")
        elseif gone or meet.left <= 0 then
            note(string.format("%s got away owing you $%d.", o.name, s.owed))
            end_meet("walk")
        end
    elseif gone then
        note(string.format("%s got away owing you $%d.", o.name, s.owed))
        end_meet("keep")
    elseif meet.stage == "short" then
        if s.aim >= 0.6 then
            scare("gun")
        elseif s.age > 0.5 and (ask("PED::IS_PED_RAGDOLL", "h->b", ped) == true or ask("PED::IS_PED_IN_MELEE_COMBAT", "h->b", ped) == true) then
            scare("shove")
        elseif P.wanted > 0 or away > 10 or meet.left <= 0 then
            note(string.format("%s left owing you $%d.", o.name, s.owed))
            log(string.format("short: left unsettled after %.0f s, %.0f m away", s.age, away))
            end_meet(if P.wanted > 0 then "flee" else "walk")
        end
    elseif s.aim >= 0.7 and away < 25 and not s.halted then
        s.halted = true
        if gives_in("shove") then
            settle(false, "gun")
        end
    elseif meet.left <= 0 or away > 150 then
        note(string.format("%s got away owing you $%d.", o.name, s.owed))
        end_meet("walk")
    end
    if meet ~= nil and not gone then
        s.last_away = away
    end
end
return M
end)()

-- ========================================================================
-- Animations
-- ========================================================================
-- Real GTA VI clips (names from the Florinida Research Library's clip list), played with
-- TASK::PLAY_ENTITY_SCRIPTED_ANIM in the layout VISE fixed in 0.9.1. Each ped has a queue
-- of clips; when it runs out, whatever was waiting for it (walking off) happens.
function Anim.setup()
local HAND = "gameplay@interaction_ped@handover@"
local CLIPS = {
    give = { HAND .. "med_duffle@hand@give@partial@stand@hold@rh", "front_0", 48, 2.7 },
    take = { HAND .. "med_duffle@hand@receive@partial@stand@hold@rh", "front_0", 48, 2.7 },
    pocket = { HAND .. "robbery@catch@unarmed@rh@pocket", "front_0", 48, 2.8 },
    pay = { HAND .. "robbery@victim@toss@default_01@rh@stand@pocket_front", "front_0", 48, 2.6 },
    pay_close = { HAND .. "robbery@victim@toss_close@default_01@lh@stand@pocket_front", "front_0", 48, 2.6 },
    pay_unwilling = { HAND .. "robbery@victim@toss@tough_01@rh@stand@pocket", "front_0", 48, 2.6 },
    hands_up = { "gameplay@interaction_ped@surrender@enter", "fwd_0", 0, 3.5 },
    hands_held = { "gameplay@interaction_ped@surrender@idle", "idle", 1, 10 },
}
local RATE = 0.85 -- a little slower than the game plays them
local jobs = {} -- ped -> { steps, at, left, after }

local function start(job, ped)
    local c = job.steps[job.at]
    local d, clip = vise.joaat(c[1]), vise.joaat(c[2])
    local p = buffer.create(0x90)
    buffer.writeu32(p, 0x08, d)
    buffer.writeu32(p, 0x0C, clip)
    buffer.writef32(p, 0x14, RATE)
    buffer.writef32(p, 0x18, 1)
    buffer.writef32(p, 0x20, 0.25)
    buffer.writef32(p, 0x24, 0.25)
    buffer.writei32(p, 0x28, -1)
    buffer.writeu32(p, 0x38, c[3])
    buffer.writeu32(p, 0x40, if bit32.band(c[3], 32) ~= 0 then 1 else 0)
    buffer.writef32(p, 0x50, -1)
    if not pcall(vise.native.call, "TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,buf->", ped, p) then
        log("anim: refused " .. c[2])
    end
    job.left = c[4] / RATE
end

-- Plays the named clips one after another on a ped, in place of what it was playing.
function Anim.play(ped, ...)
    if not ANIMATIONS or ped == nil then
        return
    end
    local steps = {}
    for _, name in { ... } do
        table.insert(steps, CLIPS[name])
    end
    local old = jobs[ped]
    jobs[ped] = { steps = steps, at = 1, wait = 0, after = old and old.after }
    for _, c in steps do
        ask("STREAMING::REQUEST_ANIM_DICT", "u32->", vise.joaat(c[1]))
    end
end

-- Runs `go` once the ped's clips are done. False when nothing is playing.
function Anim.after(ped, go)
    local job = jobs[ped]
    if job == nil then
        return false
    end
    job.after = go
    return true
end

function Anim.stop(ped)
    local job = jobs[ped]
    if job ~= nil then
        jobs[ped] = nil
        local c = job.steps[job.at]
        if c ~= nil and job.left ~= nil then
            ask("TASK::STOP_ANIM_TASK", "h,u32,u32,f32->", ped, vise.joaat(c[1]), vise.joaat(c[2]), 0.25)
        end
        if job.after then
            job.after()
        end
    end
end

function Anim.step(dt)
    for ped, job in jobs do
        if ped_gone(ped) or ped_dead(ped) then
            jobs[ped] = nil
        elseif job.left == nil then
            local c = job.steps[job.at]
            if ask("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", vise.joaat(c[1])) == true then
                start(job, ped)
            else
                job.wait += dt
                if job.wait > 3 then -- never loaded: skip it
                    log("anim: did not load " .. c[2])
                    job.left = 0
                end
            end
        else
            job.left -= dt
            if job.left <= 0 then
                job.at += 1
                job.left, job.wait = nil, 0
                if job.at > #job.steps then
                    jobs[ped] = nil
                    if job.after then
                        job.after()
                    end
                end
            end
        end
    end
end

function Anim.forget()
    jobs = {}
end
end
Anim.setup()

local function sell()
    local o = meet.order
    if not has_goods(o.items) then
        card(o.name, "You don't even have it? Come on.")
        people.annoy(o.client, -8, "stood")
        end_meet("walk")
        return
    end
    local honest = o.kind ~= "cop" and o.kind ~= "robber"
    Anim.play(P.ped, "give", if honest then "pocket" else nil)
    if not meet.window then
        Anim.play(meet.ped, "take", if honest then (if chance(0.5) then "pay" else "pay_close") else nil)
    end
    if o.kind == "cop" then
        S.busts += 1
        lose_goods(o)
        people.burn(o.client, "bust", goods_text(o.items))
        add_heat(20)
        card(o.name, pick(LINES.cop))
        ask("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", P.ped, if S.heat > 70 or o.rival == "cop" then 3 else 2)
        start_arrest()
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
    local given = lose_goods(o)
    if o.extra ~= nil then
        add_stock(o.extra.id, o.extra.n)
    end
    deal_done(o, money)
    cash_notice(money, "from " .. o.client.name)
    if money < o.offer then
        trust_change(o.client, -20)
        people.remember(o.client, "short", goods_text(o.items))
        Short.start(o, given, money)
        return
    end
    card(o.name, pick(LINES.paid))
    say(if o.saved then string.format("Sold for $%d. New contact: %s", money, o.client.name)
        else string.format("Sold %s for $%d%s", goods_text(o.items), money, if o.extra then " and " .. goods_text({ o.extra }) else ""))
    if not Deal.more(o) then
        end_meet("walk")
    end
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
        meet.final = true
        if chance(0.4 + o.client.trust / 250 + (o.client.budget - 2) * 0.1) then
            o.offer = round5(o.offer * 1.12)
            card(o.name, pick(LINES.raise_yes))
        elseif chance(0.3) then
            card(o.name, pick(LINES.raise_leave))
            people.annoy(o.client, -6, "walked")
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
    if meet.more ~= nil then -- already paid, they only wanted to know
        end_meet("walk")
        return
    elseif meet.hurry and meet.left <= 0 then
        card(o.name, pick(LINES.hurry_gone))
        people.annoy(o.client, -3, "walked")
        end_meet("walk")
        return
    end
    if o.kind == "robber" and chance(0.4) then
        start_robbery(o)
        return
    end
    if o.kind == "good" or o.kind == "cheap" then
        people.annoy(o.client, -4, "walked")
        card(o.name, pick(LINES.walk))
    elseif o.kind == "cop" then
        S.xp += 25
        people.burn(o.client, "spotted", "")
        note("They talk into their collar as you leave. Good call.")
    end
    end_meet("walk")
end

-- ========================================================================
-- Deals that go differently
-- ========================================================================
-- Every kind of customer uses all of these, so none of them gives anybody away.
function Deal.setup()
local SCENES = { "hurry", "taste", "trade", "stroll" }
local last, trade = nil, nil

-- Something they could pay with: not what they are buying.
local function find_trade(o)
    local worth = o.offer * 0.7
    local can = {}
    for _, p in PRODUCTS do
        local wanted = false
        for _, item in o.items do
            wanted = wanted or item.id == p.id
        end
        local n = math.floor(worth / unit_price(p.id) + 0.5)
        if not wanted and n >= 1 and n <= 12 then
            table.insert(can, { id = p.id, n = n })
        end
    end
    return if #can > 0 and o.offer >= 60 then pick(can) else nil
end

local function possible(scene, o)
    if scene == "taste" then
        return has_goods(o.items) and stock_of(o.items[1].id) > o.items[1].n
    elseif scene == "trade" then
        trade = find_trade(o)
        return trade ~= nil
    elseif scene == "stroll" then
        return not meet.window and not P.in_car
    end
    return true
end

function Deal.pick(o)
    if o.rival ~= nil or not chance(DEAL_SCENES) then
        return nil
    end
    local can = {}
    for _, scene in SCENES do
        if scene ~= last and possible(scene, o) then
            table.insert(can, scene)
        end
    end
    if #can == 0 then
        return nil
    end
    last = pick(can)
    log("deal: " .. last)
    return last
end

local function leaves(lines, trust)
    local o = meet.order
    card(o.name, pick(lines))
    people.annoy(o.client, trust, "walked")
    end_meet("walk")
end
local function honest(o)
    return o.kind ~= "robber" and o.kind ~= "cop"
end

Deal.begin = {
    hurry = function(o)
        o.offer = round5(o.offer * 1.12)
        meet.hurry, meet.final, meet.left = true, true, 10
        show_deal_menu()
    end,
    taste = function(o)
        open_menu({ { "Give them one " .. product_by_id[o.items[1].id].name, "taste" }, { "No free samples", "notaste" }, { "Walk away", "walk" } })
    end,
    trade = function(o)
        meet.trade = { id = trade.id, n = trade.n, cash = math.max(5, round5(o.offer * 0.5)) }
        open_menu({ { string.format("Take $%d and %s", meet.trade.cash, goods_text({ meet.trade })), "trade" }, { "Cash only", "cashonly" }, { "Walk away", "walk" } })
    end,
    stroll = function()
        open_menu({ { "Walk with them", "stroll" }, { "Right here", "stay" }, { "Walk away", "walk" } })
    end,
}

Deal.actions = {
    taste = function()
        local o = meet.order
        local id = o.items[1].id
        if stock_of(id) <= o.items[1].n then
            show_deal_menu()
            return
        end
        add_stock(id, -1)
        if honest(o) and not chance(0.78) then
            leaves(LINES.taste_bad, 0)
            note(string.format("That was one %s for free.", product_by_id[id].name))
            return
        end
        o.offer = round5(o.offer * 1.18)
        trust_change(o.client, 2)
        card(o.name, pick(LINES.taste_good))
        show_deal_menu()
    end,
    notaste = function()
        if chance(0.3) then
            leaves(LINES.taste_no, -4)
        else
            card(meet.order.name, pick(LINES.taste_ok))
            show_deal_menu()
        end
    end,
    trade = function()
        local o, t = meet.order, meet.trade
        o.offer, o.extra = t.cash, { id = t.id, n = t.n }
        sell()
    end,
    cashonly = function()
        local o = meet.order
        if honest(o) and chance(0.35) then
            leaves(LINES.cash_no, -3)
        else
            card(o.name, pick(LINES.cash_ok))
            show_deal_menu()
        end
    end,
    stroll = function()
        set_stage("stroll", between(9, 14))
        meet.lost = 0
        NpcDirector.clear_tasks(meet.ped)
        NpcDirector.set_ambient_wander(meet.ped)
        note(string.format("Stay close to %s.", meet.order.name))
    end,
    stay = function()
        if chance(if meet.order.kind == "robber" then 0.5 else 0.25) then
            leaves(LINES.stroll_no, -2)
        else
            card(meet.order.name, pick(LINES.stroll_stay))
            show_deal_menu()
        end
    end,
    more = function()
        local o, m = meet.order, meet.more
        if stock_of(m.id) < m.n or cash(m.price) == nil then
            say("Could not take the cash. Deal off")
        else
            add_stock(m.id, -m.n)
            S.earned += m.price
            S.xp += math.floor(m.price / 4)
            add_heat(1)
            trust_change(o.client, 2)
            cash_notice(m.price, "from " .. o.client.name)
            card(o.name, pick(LINES.paid))
            say(string.format("Sold %s as well for $%d", goods_text({ m }), m.price))
        end
        end_meet("walk")
    end,
    nomore = function()
        end_meet("walk")
    end,
}

-- Walking together. Somebody who wanted you alone may show why at the end of it.
function Deal.stroll(dt, away)
    local o = meet.order
    meet.lost = if away > 10 then meet.lost + dt else 0
    if meet.lost > 3 or away > 25 then
        note(string.format("You lost %s.", o.name))
        people.annoy(o.client, -4, "walked")
        end_meet("walk")
    elseif meet.left <= 0 then
        NpcDirector.clear_tasks(meet.ped)
        ask("TASK::TASK_TURN_PED_TO_FACE_ENTITY", "h,h,i32,f32,f32,f32->", meet.ped, P.ped, 1500, 0, 0, 0)
        if o.kind == "robber" and chance(0.6) then
            start_robbery(o)
            return
        end
        set_stage("deal", 60)
        o.offer = round5(o.offer * 1.1)
        card(o.name, pick(LINES.stroll_here))
        show_deal_menu()
    end
end

-- They paid and liked it: maybe something else too.
function Deal.more(o)
    if (o.kind ~= "good" and o.kind ~= "cheap") or o.rival ~= nil or P.wanted > 0 or not chance(MORE_CHANCE) then
        return false
    end
    local can = {}
    for _, id in in_stock(all_ids()) do
        if id ~= o.items[1].id then
            table.insert(can, id)
        end
    end
    if #can == 0 then
        return false
    end
    local id = pick(can)
    local n = math.min(stock_of(id), math.floor(between(1, 4)))
    meet.more = { id = id, n = n, price = math.max(5, round5(n * unit_price(id) * between(1, 1.2))) }
    set_stage("deal", 20)
    card(o.name, string.format(pick(LINES.more), product_by_id[id].name, n))
    open_menu({ { string.format("Sell %s for $%d", goods_text({ meet.more }), meet.more.price), "more" }, { "That's all for today", "nomore" } })
    return true
end
end
Deal.setup()

-- ========================================================================
-- Customers who drive
-- ========================================================================
-- The car is made on a road behind the player, the customer is put at the wheel and
-- drives up. Then they get out and walk over, or stay put and deal through the
-- window. Whatever goes wrong on the way, they come on foot instead.
function Deal.setup_cars()
local CARS = {
    { "0xF859BABFBA9680C7", "a Karin Intruder" }, { "0x334A71C4C0F2E29E", "an Albany Primo" }, { "0x3E06C57806FDECD2", "a Karin Asterope" },
    { "0x8DB3B5E206EACA67", "an old Albany Emperor" }, { "0x72373068D9E0599E", "an old Vapid Stanier" }, { "0xD955DFF62D34D472", "a Declasse Impaler" },
    { "0x4A107770FE63D53A", "a Bravado Buffalo" }, { "0x585D8E38D55ED8B4", "a Maibatsu Iota" }, { "0x98DF87F7F6F8963D", "an Ubermacht Rebla" },
}
local LAWFUL = 0x104083 -- the game's own driving style for traffic: stops for cars, people and lights
local FROM, TO = 38, 66 -- metres. A new car can only be found within about 60 m
local leaving = {} -- cars and drivers on their way out
local ordered = {} -- cars that were still being made when the deal was off

-- The closest lane to a point: x, y, z and which way it goes, or nil.
local function road(x, y, z)
    local at, heading = buffer.create(16), buffer.create(16)
    if ask("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", "v3,buf,buf,i32->b", x, y, z, at, heading, 1) ~= true then
        return nil
    end
    local rx, ry, rz, h = buffer.readf32(at, 0), buffer.readf32(at, 4), buffer.readf32(at, 8), buffer.readf32(heading, 0)
    if rx ~= rx or ry ~= ry or rz ~= rz or h ~= h or (rx == 0 and ry == 0) then
        return nil
    end
    return rx, ry, rz, h
end

local function drop_model(c)
    if c.asked then
        c.asked = false
        ask("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", c.model)
    end
end
-- Hands the car back to the game, which removes it once nobody looks.
local function drop_car(c)
    drop_model(c)
    if c.state == "car" and c.car == nil then
        c.left = 10
        table.insert(ordered, c)
    end
    if c.car ~= nil and ask("ENTITY::DOES_ENTITY_EXIST", "h->b", c.car) == true then
        local handle = buffer.create(16)
        buffer.writestring(handle, 0, c.car, 16)
        ask("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", handle)
    end
    c.car = nil
end

local function nearby()
    local out = buffer.create(16)
    ask("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", P.ped, out)
    local low, high = buffer.readu32(out, 0), buffer.readu32(out, 4)
    if low == 0 and high == 0 then
        return {}
    end
    local ok, cars = pcall(read_handles, string.format("0x%08X%08X", high, low))
    return if ok then cars else {}
end
-- The new car: the right model, at the right place, and not there before.
local function find_car(c)
    for _, car in nearby() do
        if not c.before[car] and string.lower(tostring(ask("ENTITY::GET_ENTITY_MODEL", "h->u64", car))) == string.lower(c.model) then
            local ok, x, y = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", car, false)
            if ok and type(x) == "number" and WorldNav.dist2d(x, y, c.x, c.y) < 9 then
                return car
            end
        end
    end
    return nil
end

local function inside(ped)
    return ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) == true
end
local function brake(c, ped, ms)
    ask("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", ped, c.car, 27, ms)
end
local function drive_off(c, ped, fast)
    ask("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", ped, c.car, if fast then 22 else 12, LAWFUL, false)
end

-- Starts somebody driving over, or returns false when they should just walk.
function Deal.arrive(o)
    if o.walkup or o.rival ~= nil or o.on_foot or not chance(CAR_CHANCE) then
        return false
    end
    if (ask("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", P.ped) or 0) ~= 0 then
        return false
    end
    local tx, ty, tz = road(P.x, P.y, P.z)
    if tx == nil or distance(tx, ty) > 25 or math.abs(tz - P.z) > 4 then
        log("car: no road close enough to you, coming on foot")
        return false
    end
    local start, x, y, z, h = Deal.behind(), nil, nil, nil, nil
    for i = 0, 11 do
        local angle = start + (if i % 2 == 0 then 1 else -1) * math.ceil(i / 2) * math.pi / 6
        local nx, ny, nz, nh = road(P.x + math.cos(angle) * 54, P.y + math.sin(angle) * 54, P.z)
        if nx ~= nil then
            local d = distance(nx, ny)
            -- The lane has to lead towards the player.
            if d > FROM and d < TO and math.abs(nz - P.z) < 8 and -math.sin(nh) * (tx - nx) + math.cos(nh) * (ty - ny) > 0 then
                x, y, z, h = nx, ny, nz, nh
                break
            end
        end
    end
    if x == nil then
        log("car: no good road to come from, coming on foot")
        return false
    end
    local model = pick(CARS)
    local honest = o.kind == "good" or o.kind == "cheap"
    meet = { order = o, stage = "driving", left = 120, tries = 1, patience = 150, waited = 0, nag = 0,
        car = { state = "model", model = model[1], name = model[2], x = x, y = y, z = z, heading = h, tx = tx, ty = ty, tz = tz,
            clock = 0, age = 0, still = 0, tries = 0, before = {}, asked = true, stay = honest and chance(CAR_STAY) } }
    ask("STREAMING::REQUEST_MODEL", "u64->", model[1])
    log(string.format("car: %s, %.0f m away", model[2], distance(x, y)))
    note(string.format("%s is driving over. Look for %s.", o.name, model[2]))
    return true
end

local function on_foot(why)
    local o, c, ped = meet.order, meet.car, meet.ped
    log("car: " .. why .. ", coming on foot")
    stop_meet_look()
    meet.car = nil
    drop_car(c)
    if ped ~= nil then
        cast:delete(ped)
    end
    clear_route()
    o.on_foot = true
    Deal.walk(o)
end

local function next_state(c, state)
    c.state, c.clock = state, 0
end

local function make_driver(o, c)
    local mine = meet
    cast:spawn_async({
        model = o.model, x = c.x + math.cos(c.heading) * 3, y = c.y + math.sin(c.heading) * 3, z = c.z, heading = c.heading,
        block_non_temp_events = true, behavior = "none", tag = "client", timeout_ms = 12000,
    }, function(ped, err)
        if meet ~= mine or meet.car ~= c then
            if ped ~= nil then
                cast:delete(ped)
            end
            return
        end
        if ped == nil then
            c.failed = tostring(err)
            return
        end
        meet.ped = ped
        ask("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, c.car, -1)
        if o.client.look ~= nil and SAME_LOOKS and looks.ok then
            meet.look = { job = Look.wear(ped, o.client.look) }
        end
        next_state(c, "drive")
    end)
end

-- One step of somebody driving over. Their ped and car may not be there yet.
function Deal.drive(dt, away)
    local o, c, ped = meet.order, meet.car, meet.ped
    c.clock += dt
    c.age += dt
    if c.state == "model" then
        if ask("STREAMING::HAS_MODEL_LOADED", "u64->b", c.model) == true then
            for _, car in nearby() do
                c.before[car] = true
            end
            local taken = ask("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", c.model, c.x, c.y, c.z + 0.5, c.heading)
            if taken == 1 then
                next_state(c, "car")
            elseif taken ~= 0 then -- 0: the game is busy, ask again
                on_foot("the game made no car")
            end
        end
        if c.state == "model" and c.clock > 6 and meet.car == c then
            on_foot("the car did not load")
        end
        return
    elseif c.state == "car" then
        c.car = find_car(c)
        if c.car ~= nil then
            ask("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", c.car, true, true)
            ask("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", c.car, true, true, false)
            next_state(c, "driver")
            make_driver(o, c)
        elseif c.clock > 4 then
            on_foot("the new car was not found")
        end
        return
    elseif c.state == "driver" then
        if c.failed ~= nil or c.clock > 14 then
            on_foot("no driver, " .. (c.failed or "too slow"))
        end
        return
    end

    if away > 160 then
        say(o.name .. " lost you")
        people.annoy(o.client, -5, "stood")
        end_meet("walk")
        return
    end
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
    if not ok or type(x) ~= "number" then
        return
    end
    if c.state == "drive" then
        if not c.going then
            if not inside(ped) then
                if c.clock > 2 then
                    on_foot("the driver is not in the car")
                end
                return
            end
            drop_model(c)
            c.going = true
            clear_route()
            meet.blip = blips:add_coord_blip(x, y, z, { color = WorldNav.COLORS.YELLOW, scale = 0.9 })
            ask("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->", ped, c.car, c.tx, c.ty, c.tz, 11, 0, "0x0", LAWFUL, 4, 15)
            log("car: on the way")
        end
        meet.nag += dt
        if meet.nag < 0.5 then
            return
        end
        meet.nag = 0
        blips:set_blip_coords(meet.blip, x, y, z)
        local to_go = WorldNav.dist2d(x, y, c.tx, c.ty)
        local speed = ask("ENTITY::GET_ENTITY_SPEED", "h->f32", c.car) or 0
        c.still = if speed < 0.7 then c.still + 0.5 else 0
        if to_go < 10 or away < 12 then
            log(string.format("car: there after %.0f s, %.0f m from you", c.age, away))
            brake(c, ped, 4000)
            next_state(c, "stop")
        elseif c.still >= (if c.tries == 0 then 7 else 12) then
            c.tries += 1
            c.still = 0
            log(string.format("car: standing still %.0f m from you, try %d", away, c.tries))
            if c.tries == 1 then
                ask("TASK::TASK_VEHICLE_DRIVE_STRAIGHT_TO_POINT", "h,h,v3,f32,f32,u32,b->", ped, c.car, c.tx, c.ty, c.tz, 7, 3, 0, false)
            else
                brake(c, ped, 4000)
                c.stay = false
                next_state(c, "stop")
            end
        elseif c.age > 75 then
            brake(c, ped, 4000)
            c.stay = false
            next_state(c, "stop")
        end
    elseif c.state == "stop" then
        if c.clock > 1.6 then
            if c.stay and away < 35 then
                meet.window, c.hold = true, 0
                meet.stage, meet.left = "waiting", meet.patience
                note(string.format("%s stays in the car. Walk up to the window.", o.name))
                log("car: deals through the window")
            else
                ask("TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", ped, 0, 0)
                next_state(c, "out")
            end
        end
    elseif c.state == "out" then
        local still_in = inside(ped)
        if still_in and c.clock > 5 then
            log("car: did not get out, taken out")
            ask("PED::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
        end
        if not still_in or c.clock > 7 then
            meet.stage, meet.left = "waiting", meet.patience
            ask("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, P.ped, -1, 1.8, 1.0)
            note(o.name .. " is walking over.")
        end
    end
end

-- A driver with nothing to do does strange things, so they keep braking.
function Deal.hold(dt)
    local c = meet.car
    c.hold -= dt
    if c.hold <= 0 then
        c.hold = 3
        brake(c, meet.ped, 5000)
    end
end

-- The end of a deal with somebody who came by car: they drive off in it if they can.
function Deal.leave(how)
    local c, ped = meet.car, meet.ped
    meet.car = nil
    if ped == nil or ped_gone(ped) then
        drop_car(c)
        return
    end
    drop_model(c)
    local there = c.car ~= nil and ask("ENTITY::DOES_ENTITY_EXIST", "h->b", c.car) == true
    if ped_down(ped, meet.ignore or {}) then
        cast:release(ped)
        drop_car(c)
    elseif there and inside(ped) then
        drive_off(c, ped, how == "flee")
        table.insert(leaving, { car = c, ped = ped, left = 6 })
    elseif there and how ~= "flee" and (ped_distance(ped) or 99) < 40 then
        NpcDirector.clear_tasks(ped)
        ask("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, c.car, 20000, -1, 1.0, 0)
        table.insert(leaving, { car = c, ped = ped, left = 25, walking = true })
    else
        if how == "flee" then
            NpcDirector.set_flee_from_player(ped, P.ped)
        else
            NpcDirector.clear_tasks(ped)
            NpcDirector.set_ambient_wander(ped)
        end
        cast:release(ped)
        drop_car(c)
    end
end

function Deal.step(dt)
    for i = #ordered, 1, -1 do
        local c = ordered[i]
        c.left -= dt
        c.car = find_car(c)
        if c.car ~= nil or c.left <= 0 then
            c.state = "late"
            drop_car(c)
            table.remove(ordered, i)
        end
    end
    for i = #leaving, 1, -1 do
        local l = leaving[i]
        l.left -= dt
        local gone = ped_gone(l.ped)
        if l.walking and not gone and not ped_dead(l.ped) and l.left < 23 and inside(l.ped) then
            l.walking, l.left = false, 6
            drive_off(l.car, l.ped, false)
        elseif gone or l.left <= 0 or ped_dead(l.ped) then
            if not gone then
                if l.walking and not ped_dead(l.ped) then
                    NpcDirector.clear_tasks(l.ped)
                    NpcDirector.set_ambient_wander(l.ped)
                end
                cast:release(l.ped)
            end
            drop_car(l.car)
            table.remove(leaving, i)
        end
    end
end

-- For a save that loads or a script that stops.
function Deal.forget()
    if meet ~= nil and meet.car ~= nil then
        drop_car(meet.car)
        meet.car = nil
    end
    for _, l in leaving do
        drop_car(l.car)
    end
    leaving = {}
end
function Deal.drop_car()
    if meet.car ~= nil then
        drop_car(meet.car)
        meet.car = nil
    end
end
end
Deal.setup_cars()

local function recover(down)
    people.burn(meet.order.client, if down == "dead" then "killed" else "beaten", goods_text(meet.taken))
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
        people.burn(o.client, "refused", goods_text(o.items))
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

for name, action in Short.actions do
    ACTIONS[name] = action
end
for name, action in Deal.actions do
    ACTIONS[name] = action
end

local function walk_to_player()
    ask("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", meet.ped, P.ped, -1, 1.8, 1.0)
end

-- The client appears near the player and walks up, for orders and walk-ups alike.
local function spawn_client(o, again)
    stop_meet_look()
    if not again and Deal.arrive(o) then
        return
    end
    local tries = if again then meet.tries + 1 else 1
    local left = if again then meet.patience elseif o.walkup then 45 else 150
    meet = { order = o, stage = "spawning", left = 20, tries = tries, patience = left, waited = 0, nag = 0 }
    local mine = meet
    local x, y, z, how = near_player(if tries > 1 then 10 else 24)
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
        if o.client.look ~= nil and SAME_LOOKS and looks.ok then
            meet.look = { job = Look.wear(ped, o.client.look) }
        end
        clear_route()
        meet.blip = blips:add_coord_blip(x, y, z, { color = WorldNav.COLORS.YELLOW, scale = 0.9 })
        walk_to_player()
        if tries == 1 and not o.walkup then
            note(o.name .. " sees you and is walking over.")
        end
    end)
end

-- Somebody already walking down the street near the player, or nil. Leaves out
-- mission characters, police, drivers, and people who are working, sitting or busy.
local LEAVE_ALONE = { [COP_GROUP] = true, [0x11CA4541] = true, [0xAD7B8C13] = true, [0x880E50D5] = true } -- police, law, military, companions
local last_passerby = nil
Deal.walk = spawn_client
local function suits(ped, near, far)
    if type(ped) ~= "string" or not vise.native.handle_valid(ped) or ped == P.ped or ped == last_passerby then
        return false
    end
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
    if not ok or type(x) ~= "number" or math.abs(z - P.z) > 2.5 or distance(x, y) < near or distance(x, y) > far then
        return false
    end
    for _, check in { "ENTITY::IS_ENTITY_A_MISSION_ENTITY", "PED::IS_PED_A_PLAYER", "PED::IS_PED_SITTING_IN_ANY_VEHICLE",
        "PED::IS_PED_FLEEING", "PED::IS_PED_IN_MELEE_COMBAT", "PED::IS_PED_RAGDOLL", "ENTITY::IS_ENTITY_DEAD" } do
        if ask(check, "h->b", ped) ~= false then
            return false
        end
    end
    local group = ask("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32", ped)
    return ask("PED::IS_PED_HUMAN", "h->b", ped) == true
        and (near == 0 or ask("PED::IS_PED_USING_ANY_SCENARIO", "h,b->b", ped, true) == false)
        and type(group) == "number" and not LEAVE_ALONE[group % 4294967296]
end

local function find_passerby()
    local found, seen = {}, {}
    local start = rand() * math.pi * 2
    for i = 0, 15 do
        local angle, radius = start + i * math.pi / 4, if i < 8 then 11 else 22
        local out = buffer.create(16)
        if ask("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b", P.x + math.cos(angle) * radius, P.y + math.sin(angle) * radius,
            P.z, 9, true, true, out, false, false, false, false) == true then
            local ped = buffer.readstring(out, 0, 16)
            if not seen[ped] then
                seen[ped] = true
                if suits(ped, 4, 32) then
                    table.insert(found, ped)
                end
            end
        end
    end
    return if #found > 0 then pick(found) else nil
end

-- Turns a passer-by into the client of a walk-up order.
local function borrow_client(o, ped)
    last_passerby = ped
    cast:track(ped, "client")
    ask("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    ask("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    meet = { order = o, stage = "waiting", left = 45, tries = 1, patience = 45, waited = 0, nag = 0, ped = ped, borrowed = true }
    clear_route()
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
    if ok and type(x) == "number" then
        meet.blip = blips:add_coord_blip(x, y, z, { color = WorldNav.COLORS.YELLOW, scale = 0.9 })
        log(string.format("passer-by %.0f m away becomes a client", distance(x, y)))
    end
    -- They are who they are: take their real sex and looks, not the made-up ones.
    local p = o.client
    p.model, p.look = ask("ENTITY::GET_ENTITY_MODEL", "h->u64", ped) or p.model, nil
    local female = ask("PED::IS_PED_MALE", "h->b", ped) == false
    if female ~= p.female then
        p.female, p.name = female, people.new_name(female)
    end
    NpcDirector.clear_tasks(ped)
    walk_to_player()
end

local function on_mission()
    local ok, flag = pcall(vise.gameui.mission_flag)
    return ok and flag == true
end

-- ========================================================================
-- Rivals: people you crossed, who come back
-- ========================================================================
Rivals.setup = function()
local STREET = { "Crowbar", "Switch", "Knuckles", "Two Times", "Mosquito", "Payback", "Sunday", "Rust", "Teeth", "Hurricane", "No Change", "Static" }
local clock, text_in = 0, 300

local function active()
    local out = {}
    for _, p in people.list do
        if p.rival ~= nil and p.rival.state == "active" then
            table.insert(out, p)
        end
    end
    table.sort(out, function(a, b)
        local x, y = a.rival.rank * 100 + a.rival.hate, b.rival.rank * 100 + b.rival.hate
        return if x ~= y then x > y else a.id < b.id
    end)
    return out
end

function Rivals.name(p)
    return if p.rival and p.rival.street ~= "" then string.format('%s "%s"', p.name, p.rival.street) else p.name
end

local function line(key, p)
    local lines = {}
    for _, l in LINES[key] or {} do
        if p.past_goods ~= "" and p.past_goods ~= "nothing" or not string.find(l, "%s", 1, true) then
            table.insert(lines, l)
        end
    end
    return (string.gsub(pick(lines), "%%s", (string.gsub(p.past_goods, "%%", ""))))
end

-- Only so many at once: the ones who care least go quiet.
local function trim()
    local all, cops = 0, 0
    for _, p in active() do
        local cop = p.lean == "cop"
        if all >= RIVALS_MAX or (cop and cops >= 2) then -- two undercovers at most, or it is all police
            p.rival.state = "quiet"
        else
            all += 1
            cops += if cop then 1 else 0
        end
    end
end

-- How likely it is their turn.
local function weight(p)
    return (p.rival.rank * 10 + p.rival.hate) * (if p.lean == "cop" then 0.35 else 1)
end

local function change(p, what)
    local v = p.rival
    v.hate, v.rank = math.clamp(v.hate, 0, 100), math.clamp(v.rank, 1, 5)
    if v.rank >= 3 and v.street == "" then
        v.street = pick(STREET)
        note(string.format("People call %s \"%s\" now.", p.name, v.street))
    end
    people.dirty = true
    log(string.format("rival: %s %s: rank %d, won %d, lost %d, hate %d, %s", p.name, what, v.rank, v.won, v.lost, math.floor(v.hate), v.state))
    trim()
end

local function cross(p)
    local first = p.rival == nil
    if first then
        p.rival = { rank = 1, won = 0, lost = 0, hate = 40, met = 0, back = false, state = "active", street = "" }
    elseif p.rival.state ~= "dead" then
        p.rival.state = "active"
    end
    return p.rival, first
end

function Rivals.won(p)
    if not RIVALS then
        return
    end
    local v, first = cross(p)
    v.won += 1
    v.hate = math.max(20, v.hate - 5)
    if not first then
        v.rank += 1
    end
    if p.temper == "coward" and v.won >= 2 then
        v.state = "quiet" -- they pushed their luck and know it
    end
    change(p, "won")
end

function Rivals.lost(p)
    if not RIVALS then
        return
    end
    local v = cross(p)
    v.lost += 1
    v.hate += 15
    if p.lean == "cop" and v.lost >= 3 then
        v.state = "done"
    end
    change(p, "lost")
end

-- Everything that makes an enemy goes through people.burn.
local burn = people.burn
people.burn = function(p, past, goods)
    burn(p, past, goods)
    if not RIVALS or past == "spotted" then
        return
    end
    local final = meet ~= nil and meet.order.rival == "last" and meet.order.client == p
    if past == "robbed" then
        Rivals.won(p)
    elseif past == "refused" or past == "bust" then
        cross(p).hate += 10
        change(p, past)
    elseif past == "beaten" then
        Rivals.lost(p)
        if final then
            p.rival.state = "done"
            note(string.format("%s won't be back.", Rivals.name(p)))
        end
    elseif past == "killed" then
        local v = cross(p)
        v.lost += 1
        if not final and not v.back and v.state ~= "dead" and chance(RIVAL_SURVIVES) then
            v.back, v.hate = true, v.hate + 40
        else
            v.state = "dead"
        end
        change(p, "killed")
    end
end

-- After a save is loaded. People from before rivals existed who already had a reason get one.
function Rivals.loaded()
    clock, text_in = RIVAL_EVERY_S * between(0.4, 0.7), between(RIVAL_TEXT_S[1], RIVAL_TEXT_S[2])
    if not RIVALS then
        return
    end
    local n = 0
    for _, p in people.list do
        if p.burned and p.rival == nil and (p.past == "robbed" or p.past == "refused" or p.past == "beaten" or p.past == "bust") then
            p.rival = { rank = 1, won = if p.past == "robbed" then 1 else 0, lost = if p.past == "beaten" then 1 else 0, hate = 40, met = 0,
                back = false, state = "active", street = "" }
            people.dirty = true
            n += 1
        end
    end
    trim()
    if n > 0 or #active() > 0 then
        log(string.format("rivals: %d after you, %d of them new", #active(), n))
    end
end

-- For the phone: who is after you, the worst first, then who is done.
function Rivals.page()
    local out = {}
    for _, p in active() do
        local v = p.rival
        table.insert(out, { Rivals.name(p), v.rank, math.floor(v.hate), if v.met >= 2 then p.temper else "?", people.past_text(p), v.won, v.lost })
    end
    return out
end

-- What they come back as. Nil: they only send a text.
local function style_of(p)
    local v = p.rival
    if p.lean == "cop" then
        return "cop"
    elseif v.lost >= 3 then
        return if chance(RIVAL_PEACE) then "peace" else "last"
    end
    local grudge = p.past == "beaten" or p.past == "killed" or p.past == "refused"
    if p.temper == "coward" then
        return if grudge then (if chance(RIVAL_PAYS) then "pay" else nil) else "rob"
    end
    local style = if p.temper == "schemer" then "setup" elseif grudge then "ambush" else "rob"
    if p.temper == "schemer" and p.past == "killed" and stock_total() < 30 then
        return nil -- waits until you are worth it
    end
    return if chance(RIVAL_LUCK) then pick({ "ambush", "rob", "setup" }) else style
end

-- What they are after: more of it the higher they stand.
local function wants(p)
    local left, items = 2 + 2 * p.rival.rank, {}
    local ids = in_stock(all_ids())
    while left > 0 and #ids > 0 and #items < 3 do
        local id = table.remove(ids, math.min(#ids, math.floor(rand() * #ids) + 1))
        local n = math.min(left, stock_of(id))
        table.insert(items, { id = id, n = n })
        left -= n
    end
    return items
end

-- Between customers, when enough time has passed. True when somebody is on the way.
function Rivals.comeback()
    if not RIVALS or clock > 0 then
        return false
    end
    clock = 5 -- when it does not work out now, look again in a moment
    local list = active()
    if #list == 0 then
        return false
    end
    local total = 0
    for _, p in list do
        total += weight(p)
    end
    local at, who = rand() * total, list[1]
    for _, p in list do
        at -= weight(p)
        if at < 0 then
            who = p
            break
        end
    end
    local style = style_of(who)
    if style ~= "setup" and P.in_car then
        return false
    end
    local items = wants(who)
    if style == nil or #items == 0 then
        clock = RIVAL_EVERY_S * 0.4
        return false
    end
    clock = RIVAL_EVERY_S * between(1, 1.3)
    local o = { client = who, name = if style == "cop" then "Stranger" elseif style == "setup" then "Unknown number" else Rivals.name(who),
        model = who.model, kind = if style == "cop" then "cop" else "robber", items = items, qty = 0, walkup = style ~= "setup",
        left = 75, accepted = false, rival = style }
    for _, item in items do
        o.qty += item.n
    end
    o.offer = round5(order_fair(o) * between(OFFER.cop[1], OFFER.cop[2]))
    o.text = order_line("good", items, who.voice)
    people.turn += 1
    log(string.format("rival: %s comes back, %s, rank %d", who.name, style, who.rival.rank))
    if style == "setup" then
        o.x, o.y, o.z, o.place = find_spot()
        order = o
        card(o.name, string.format("%s $%d.", o.text, o.offer))
        say("New text from " .. o.name)
    else
        spawn_client(o)
    end
    return true
end

function Rivals.hostile(o)
    return o.rival == "ambush" or o.rival == "last" or o.rival == "setup"
end

local function attack(ped, gun)
    if gun then
        arm(ped)
    else
        NpcDirector.set_combat_target(ped, P.ped)
    end
end

-- Friends who come along. They run as soon as the rival is down.
local function bring_mates(p)
    local v = p.rival
    local n = if v.rank >= 4 then 2 elseif v.rank >= 2 or p.temper == "hothead" then 1 else 0
    local mine = meet
    mine.mates = {}
    for _ = 1, n do
        local x, y, z = near_player(14)
        cast:spawn_async({
            model = pick(people.models), x = x, y = y, z = z, heading = WorldNav.heading_between(x, y, P.x, P.y),
            block_non_temp_events = true, behavior = "none", tag = "mate", timeout_ms = 12000,
        }, function(ped, err)
            if ped == nil then
                log("rival: a friend did not show up: " .. tostring(err))
            elseif meet ~= mine or mine.stage ~= "fight" then
                cast:delete(ped)
            else
                table.insert(mine.mates, ped)
                attack(ped, v.rank >= 5)
            end
        end)
    end
end

function Rivals.scatter()
    if meet == nil or meet.mates == nil then
        return
    end
    for _, ped in meet.mates do
        if not ped_gone(ped) then
            if not ped_down(ped) then
                NpcDirector.clear_tasks(ped)
                NpcDirector.set_flee_from_player(ped, P.ped)
            end
            cast:release(ped)
        end
    end
    meet.mates = nil
end

local function fight(o)
    set_stage("fight", 150)
    attack(meet.ped, o.client.rival.rank >= 3)
    bring_mates(o.client)
end

-- They reached you.
function Rivals.greet(o)
    local p = o.client
    local v = p.rival
    clear_route()
    NpcDirector.clear_tasks(meet.ped)
    meet.ignore = false_alarms(meet.ped)
    v.met += 1
    people.dirty = true
    o.name = Rivals.name(p)
    local style = o.rival
    if style == "pay" then
        card(o.name, pick(LINES.rival_pay))
        local amount = round5(between(80, 160) * v.rank + level() * 20)
        if cash(amount) ~= nil then
            S.earned += amount
            cash_notice(amount, "from " .. p.name)
            note(string.format("%s paid you $%d to leave them alone.", p.name, amount))
        end
        v.state = "done"
        people.remember(p, "paid", "")
        log("rival: paid and done")
        end_meet("flee")
    elseif style == "peace" then
        card(o.name, pick(LINES.rival_peace))
        set_stage("peace", 40)
        open_menu({ { "Make peace", "rival_yes" }, { "Not a chance", "rival_no" } })
    elseif style == "rob" or (style == "setup" and p.past == "robbed" and chance(0.6)) then
        card(o.name, line("rival_" .. p.past, p))
        set_stage("robbery", 15)
        open_menu({ { "Hand it over", "give" }, { "Refuse", "refuse" } })
    else
        card(o.name, if style == "last" then pick(LINES.rival_last) else line("rival_" .. p.past, p))
        fight(o)
    end
end

ACTIONS.rival_yes = function()
    local p = meet.order.client
    card(meet.order.name, pick(LINES.rival_yes))
    p.rival.state, p.burned, p.trust, p.lean = "done", false, 15, if p.lean == "robber" then "cheap" else p.lean
    p.deals = math.max(1, p.deals)
    people.remember(p, "peace", "")
    note(string.format("%s is a customer again. Don't expect much trust.", p.name))
    log("rival: peace")
    S.xp += 40
    end_meet("walk")
end
ACTIONS.rival_no = function()
    local o = meet.order
    card(o.name, pick(LINES.rival_no))
    o.client.rival.hate = math.min(100, o.client.rival.hate + 20)
    people.dirty = true
    if o.client.temper ~= "coward" and chance(0.6) then
        o.rival = "last"
        fight(o)
    else
        end_meet("flee")
    end
end

function Rivals.step_peace(gone, dead, away)
    local o = meet.order
    if not gone and ped_down(meet.ped, meet.ignore) then
        people.burn(o.client, if dead then "killed" else "beaten", "")
        note("They came to make peace. Cold.")
        end_meet("keep")
    elseif gone or P.dead or away > 12 or meet.left <= 0 then
        end_meet("walk")
    end
end

-- Runs while you deal: time until the next one in person, and their texts.
function Rivals.step(dt)
    clock = math.max(0, clock - dt)
    if not RIVALS then
        return
    end
    text_in -= dt
    if text_in > 0 or P.wanted > 0 or on_mission() then
        return
    end
    text_in = between(RIVAL_TEXT_S[1], RIVAL_TEXT_S[2])
    local list = {}
    for _, p in active() do
        if p.lean ~= "cop" then
            table.insert(list, p)
        end
    end
    if #list == 0 then
        return
    end
    local p, friends = pick(list), {}
    for _, q in people.contacts(20) do
        if not q.burned and q.trust >= 20 then
            table.insert(friends, q)
        end
    end
    if #friends > 0 and chance(0.4) then
        card(pick(friends).name, (string.gsub(pick(LINES.text_warn), "%%s", (string.gsub(Rivals.name(p), "%%", "")))))
    elseif LINES["text_" .. p.past] then
        card(Rivals.name(p), line("text_" .. p.past, p))
    end
end
end

Rivals.setup()

-- Walking up to somebody: hold L2 near them and press Triangle. Works whether or
-- not Burner is open. Shown as one of the game's own button prompts, like the choices
-- in a deal; the floating prompt on the person is only for when that can't be made.
local Offer = { asked = {}, count = 0 }
Offer.setup = function() -- a function of its own, as a script may only have 200 locals
local ok_prompt, Prompt = pcall(require, "prompt_helpers")
local HOLD = { does = "L2", pads = { "L2", "LT" }, controls = { "INPUT_AIM", "INPUT_SCRIPT_LT", "INPUT_FRONTEND_LT", "INPUT_INTERACT_LOCKON" } }
local PRESS = { does = "Triangle", pads = { "TRIANGLE" }, controls = { "INPUT_CONTEXT_Y", "INPUT_SCRIPT_RUP", "INPUT_FRONTEND_Y", "INPUT_ENTER" } }
for _, button in { HOLD, PRESS } do
    button.hashes = {}
    for _, name in button.controls do
        table.insert(button.hashes, vise.joaat(name))
    end
end
local target, prompt, look_in, was_down, was_held, why_not = nil, nil, 0, true, false, nil

local native = nil -- the game's button prompt, when that is the one on screen

local function hide()
    if prompt ~= nil then
        pcall(Prompt.remove, prompt)
    end
    if native ~= nil then
        pcall(vise.gameui.prompt_hide, native)
    end
    target, prompt, native = nil, nil, nil
end

-- VISE puts a single prompt on Cross. Its id is the game's own, so the game can be
-- told to use Triangle instead.
local function show_native()
    local ok, id, why = pcall(vise.gameui.prompt, "Offer drugs")
    if not ok or type(id) ~= "number" then
        return false, if ok then why else id
    end
    local moved, answer = pcall(vise.native.call, "HUD::_UI_PROMPT_SET_CONTROL_ACTION", "i32,u32->i32", id, PRESS.hashes[1])
    if not moved then
        pcall(vise.gameui.prompt_hide, id)
        return false, answer
    end
    native = id
    return true, answer
end
Offer.hide = hide

local function down(button)
    local how = button_down(button)
    if how ~= nil and not button.told then
        button.told = true
        log(string.format("offer: %s read as %s", button.does, how))
    end
    return how ~= nil
end

function Offer.pressing()
    return down(PRESS)
end

-- Why there is no offering right now, or nil when there is.
local function blocked()
    return if save_generation == nil then "no save loaded"
        elseif P.dead or P.in_car then "in a car or down"
        elseif P.wanted > 0 then "wanted"
        elseif meet ~= nil then "already dealing"
        elseif loader ~= nil or ditch ~= nil then "busy with the bag"
        elseif stock_total() == 0 then "nothing loaded to sell"
        elseif on_mission() then "on a mission"
        elseif ask("WEAPON::IS_PED_ARMED", "h,i32->b", P.ped, 6) == true then "gun out"
        else nil
end

local told = {}
local function tell(what)
    if not told[what] then
        told[what] = true
        log("offer: " .. what)
    end
end

-- Who the player means: whoever the game has targeted, otherwise the closest person.
local function find_target()
    for _, native in { "PLAYER::GET_PLAYER_TARGET_ENTITY", "PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT" } do
        local out = buffer.create(16)
        if ask(native, "i32,buf->b", 0, out) == true then
            local ped = buffer.readstring(out, 0, 16)
            if ask("ENTITY::IS_ENTITY_A_PED", "h->b", ped) == true then
                return if not Offer.asked[ped] and suits(ped, 0, 4.5) then ped else nil
            end
        end
    end
    local best, best_d = nil, 3.5
    for i = 0, 4 do
        local angle, radius = i * math.pi / 2, if i == 4 then 0 else 1.5
        local out = buffer.create(16)
        if ask("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b", P.x + math.cos(angle) * radius, P.y + math.sin(angle) * radius,
            P.z, 3.5, true, true, out, false, false, false, false) == true then
            local ped = buffer.readstring(out, 0, 16)
            local d = ped_distance(ped) or 99
            if d < best_d and not Offer.asked[ped] and suits(ped, 0, 4.5) then
                best, best_d = ped, d
            end
        end
    end
    return best
end

local function offer(ped)
    if Offer.count > 200 then
        Offer.asked, Offer.count = {}, 0
    end
    Offer.asked[ped] = true
    Offer.count += 1
    local liked = in_stock(all_ids())
    if not chance(math.min(math.max(0.8, OFFER_YES), OFFER_YES + 0.03 * (level() - 1))) then
        local scared = chance(OFFER_SCARED)
        card("Stranger", pick(if scared then LINES.offer_scared else LINES.offer_no))
        log("offer: " .. (if scared then "scared" else "no"))
        if scared then
            NpcDirector.set_flee_from_player(ped, P.ped)
            add_heat(10)
            if S.heat > 60 then
                ask("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", P.ped, 1)
            end
        end
        return
    end
    local o = make_order(true, people.new(pick(liked)))
    if o == nil then
        return
    end
    log("offer: interested")
    borrow_client(o, ped)
    meet.offered = true
end

-- Every frame, so a quick press is not missed.
function Offer.step(dt)
    look_in -= dt
    local held = (target ~= nil or look_in <= 0 or was_held) and down(HOLD)
    if not held then
        if target ~= nil or was_held then
            hide()
        end
        if look_in <= 0 then
            look_in = 0.1
        end
        was_down, was_held = true, false
        return
    end
    if not was_held then
        was_held, look_in = true, 0
    end
    if look_in <= 0 then
        look_in = 0.25
        why_not = blocked()
        local ped = if why_not == nil then find_target() else nil
        if why_not ~= nil then
            tell("not now, " .. why_not)
        else
            tell(if ped ~= nil then "found somebody" else "nobody suitable close enough")
        end
        if ped == nil then
            hide()
        elseif native ~= nil then
            target = ped -- the same prompt, for somebody else now
        elseif ped ~= target then
            hide()
            target = ped
            local ok, why = show_native()
            if not Offer.told then
                Offer.told = true
                log(string.format("offer: the game's prompt: %s, %s", if ok then "shown" else "not shown", tostring(why)))
            end
            if not ok then
                local made, id = false, nil
                if ok_prompt then
                    made, id = pcall(Prompt.on, ped, "OFFER DRUGS", 0, 0, 1)
                end
                if made and type(id) == "number" then
                    prompt = id
                elseif not Offer.noted then
                    Offer.noted = true
                    note("Triangle: offer drugs")
                end
            end
        end
    end
    local now = down(PRESS)
    local pressed = now and not was_down
    was_down = now
    if prompt ~= nil and not pressed then
        -- The prompt knows about its button too.
        local ok, done = pcall(Prompt.pressed, prompt)
        if ok and done == true then
            pressed = true
            log("offer: Triangle read from the prompt")
        end
    end
    if pressed and target ~= nil and blocked() == nil then
        local ped = target
        hide()
        offer(ped)
    end
end
end
Offer.setup()

-- Drop bags: part of the stock left on the ground. What is in them is kept in the
-- story save, so the bag on the ground is only there to look at: a backpack, which
-- is never a bag of the player's own (those are in BAG_MODELS).
local Stash = {}
Stash.setup = function()
local ok_prompt, Prompt = pcall(require, "prompt_helpers")
local MODEL = vise.mm3_64("prop_am_backpack_01a")
local MOST = 5
local REACH = 2 -- metres
-- The objective style: a dot, and one that is known to draw. Not the waypoint style.
local MARKER = { style = 0x1857A152, scale = 1 }
local marks = WorldNav.BlipTracker.new()
local near, prompt, look_in, was_down = nil, nil, 0, true

local function contents(bag)
    local parts = {}
    for _, p in PRODUCTS do
        if bag.items[p.id] then
            table.insert(parts, bag.items[p.id] .. " " .. p.name)
        end
    end
    return table.concat(parts, ", ")
end

local function away(bag)
    return if math.abs(bag.z - P.z) > 4 then math.max(5, distance(bag.x, bag.y)) else distance(bag.x, bag.y)
end

local function nearest()
    local best, best_d = nil, math.huge
    for _, bag in S.stashes do
        local d = away(bag)
        if d < best_d then
            best, best_d = bag, d
        end
    end
    return best, best_d
end

-- The bag on the ground. Looked up every time, as a handle kept for long may be dead.
local function find(bag)
    for _, mission in { false, true } do
        local h = ask("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b->h", bag.x, bag.y, bag.z, 2.5, MODEL, false, mission)
        if type(h) == "string" and vise.native.handle_valid(h) then
            return h
        end
    end
    return nil
end

local function take_away(bag)
    local h = find(bag)
    if h ~= nil then
        ask("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
        local b = buffer.create(16)
        buffer.writestring(b, 0, h, 16)
        ask("ENTITY::DELETE_ENTITY", "buf->", b)
    end
    bag.shown, bag.tries, bag.asked = false, 0, nil
end

local function forget_name(bag)
    if bag.name_key ~= nil then
        pcall(vise.gameui.text_key_release, bag.name_key)
    end
    bag.name_key, bag.name = nil, nil
end

local function unmark(bag)
    if bag.mark ~= nil then
        marks:remove_blip(bag.mark)
        bag.mark = nil
    end
    forget_name(bag)
end

-- What the map calls the marker; without this it says "Objective".
local function name_marker(bag)
    local name = "Stash: " .. contents(bag)
    if bag.mark == nil or bag.name == name or bag.unnamed then
        return
    end
    local ok, key, why = pcall(vise.gameui.text_key, name)
    if not ok or type(key) ~= "number" then
        bag.unnamed = true
        log("stash: marker not named: " .. tostring(if ok then why else key))
        return
    end
    ask("MAP::_BLIP_SET_TEXT_BY_HASH", "i32,u32->", bag.mark, key)
    forget_name(bag) -- the old words, now that they are no longer shown
    bag.name, bag.name_key = name, key
end

-- The game can call a live marker gone when another of its scripts is running, so
-- its place is asked first. Only when both say so is it made again.
local function mark_gone(bag)
    local ok, x, y, z = pcall(vise.native.call, "MAP::GET_BLIP_COORDS", "i32->v3", bag.mark)
    return ok and x == 0 and y == 0 and z == 0 and ask("MAP::DOES_BLIP_EXIST", "i32->b", bag.mark) == false
end

local function hide()
    if prompt ~= nil then
        pcall(Prompt.remove, prompt)
    end
    near, prompt, was_down = nil, nil, true
end

-- Everything of these bags in the world goes; what is in them stays in the save.
function Stash.forget()
    hide()
    for _, bag in S.stashes do
        if bag.shown then
            take_away(bag)
        end
        unmark(bag)
    end
    marks:cleanup()
end

function Stash.text()
    if #S.stashes == 0 then
        return "Nothing stashed"
    end
    local bag, d = nearest()
    return string.format("%d stashed. Nearest, %d m: %s", #S.stashes, math.floor(d), contents(bag))
end

function Stash.drop(id, n)
    n = math.min(math.floor(n), stock_of(id))
    if save_generation == nil then
        say("Save not ready. Try again")
        return
    elseif n < 1 then
        say("You have none loose")
        return
    elseif P.dead or P.in_car then
        say("Get out of the car first")
        return
    elseif meet ~= nil then
        say("Not in the middle of a deal")
        return
    end
    local bag, d = nearest()
    if bag == nil or d > 3 then
        if #S.stashes >= MOST then
            say(string.format("%d stashes is the most", MOST))
            return
        end
        -- A step in front of the player, just above the ground.
        local heading = ask("ENTITY::GET_ENTITY_HEADING", "h->f32", P.ped) or 0
        bag = { x = P.x - math.sin(heading) * 0.8, y = P.y + math.cos(heading) * 0.8, z = P.z - 0.7, items = {} }
        table.insert(S.stashes, bag)
    end
    bag.fresh = 8
    bag.items[id] = (bag.items[id] or 0) + n
    add_stock(id, -n)
    if not save() then
        bag.items[id] -= n
        add_stock(id, n)
        if bag.items[id] == 0 then
            bag.items[id] = nil
        end
        if next(bag.items) == nil then
            table.remove(S.stashes, table.find(S.stashes, bag))
        end
        say("Save not ready. Nothing was dropped")
        return
    end
    log(string.format("stash: %d %s left at %.1f, %.1f, %.1f", n, id, bag.x, bag.y, bag.z))
    look_in = 0
    note(string.format("Stashed %d %s here. It's on your map.", n, product_by_id[id].name))
end

local function pick_up(bag)
    local what = contents(bag)
    local at = table.find(S.stashes, bag)
    hide()
    take_away(bag)
    unmark(bag)
    for id, n in bag.items do
        add_stock(id, n)
    end
    table.remove(S.stashes, at)
    save()
    log("stash: picked up " .. what)
    note("Picked up " .. what .. ".")
end

-- The bag is put out when the player comes near, and put away when they are far off.
local function keep_shown(bag, d, dt)
    if d > 90 then
        if bag.shown then
            take_away(bag)
        end
        bag.tries = 0
        return
    elseif d > 60 then
        return
    end
    bag.look = (bag.look or 0) - dt
    if bag.look > 0 then
        return
    end
    bag.look = if bag.shown then 3 else 0.5
    if find(bag) ~= nil then
        if not bag.shown then
            bag.shown = true
            log("stash: the bag is there")
        end
        return
    end
    bag.shown = false
    bag.tries = bag.tries or 0
    if bag.tries < 3 and (bag.asked == nil or vise.time.clock() - bag.asked > 5) then
        bag.tries += 1
        bag.asked = vise.time.clock()
        local answer = ask("VISE::_CREATE_OBJECT", "u64,v3,b->i32", MODEL, bag.x, bag.y, bag.z, true)
        log(string.format("stash: asked for the bag, try %d: answer %s", bag.tries, tostring(answer)))
    end
end

-- Every frame, so a quick press is not missed.
function Stash.step(dt)
    marks:tick() -- tries again on a marker the game did not remove
    if #S.stashes == 0 then
        if near ~= nil then
            hide()
        end
        return
    end
    look_in -= dt
    if look_in <= 0 then
        look_in = 0.25
        for _, bag in S.stashes do
            -- The marker stays for as long as the stash does, and comes back if the game drops it.
            bag.mark_in = (bag.mark_in or 0) - 0.25
            if bag.mark_in <= 0 then
                bag.mark_in = 5
                if bag.mark ~= nil and mark_gone(bag) then
                    unmark(bag)
                end
                if bag.mark == nil then
                    bag.mark = marks:add_coord_blip(bag.x, bag.y, bag.z, MARKER)
                    if not bag.told then
                        bag.told = true
                        log("stash: map marker " .. tostring(bag.mark))
                    end
                end
            end
            name_marker(bag)
            local d = away(bag)
            keep_shown(bag, d, 0.25)
            -- Just dropped: not offered back until you walked off or a moment has passed.
            if bag.fresh ~= nil then
                bag.fresh -= 0.25
                if d > REACH + 1 or bag.fresh <= 0 then
                    bag.fresh = nil
                end
            end
        end
        local bag, d = nearest()
        local ok_now = save_generation ~= nil and d <= REACH and bag.fresh == nil and meet == nil and not P.in_car and not P.dead
        if not ok_now then
            hide()
        elseif near ~= bag then
            hide()
            near = bag
            local ok, id = false, nil
            if ok_prompt then
                ok, id = pcall(Prompt.at, bag.x, bag.y, bag.z + 0.6, "TAKE STASH")
            end
            if ok and type(id) == "number" then
                prompt = id
            else
                note("Triangle: take your stash")
            end
        end
    end
    if near == nil then
        return
    end
    local now = Offer.pressing()
    local pressed = now and not was_down
    was_down = now
    if prompt ~= nil and not pressed then
        local ok, done = pcall(Prompt.pressed, prompt)
        pressed = ok and done == true
    end
    if pressed then
        pick_up(near)
    end
end
end
Stash.setup()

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
    if meet.window then
        meet.waited = 0 -- they are not the one walking
    elseif meet.waited > 25 or (other_level and meet.waited > 4) then
        log(string.format("client stuck %.0f m away, %+.1f m up", away, z - P.z))
        if meet.tries < 4 and away < 60 then
            meet.patience = meet.left
            Deal.drop_car()
            if meet.borrowed then
                let_go("walk") -- they live here; somebody new comes instead
            else
                cast:delete(meet.ped)
            end
            clear_route()
            spawn_client(o, true)
            return
        end
        meet.waited = 0
    end
    if math.floor(meet.waited) % 5 == 4 and not meet.window then
        walk_to_player()
    end
end

local function step_meet(dt)
    local o, ped = meet.order, meet.ped
    meet.left -= dt
    if meet.look ~= nil then
        step_meet_look(dt)
    end
    if meet.stage == "spawning" then
        if meet.left <= 0 then
            say(o.name .. " didn't show up")
            end_meet("keep")
        end
        return
    end
    if meet.stage == "driving" and ped == nil then
        if P.dead then
            end_meet("keep")
        else
            Deal.drive(dt, 0)
        end
        return
    end
    local gone = ped_gone(ped)
    local dead = not gone and ped_dead(ped)
    local away = if gone then 999 else ped_distance(ped) or 999
    if meet.window and not gone and not dead then
        Deal.hold(dt)
    end

    if meet.stage == "waiting" or meet.stage == "deal" or meet.stage == "driving" or meet.stage == "stroll" then
        if o.rival ~= nil and not gone and meet.ignore == nil then
            meet.ignore = false_alarms(ped) -- asked once, while they are surely fine
        elseif o.rival ~= nil and not gone and ped_down(ped, meet.ignore) then
            -- You got to them first.
            people.burn(o.client, if dead then "killed" else "beaten", "")
            add_heat(if dead then 12 else 4)
            note(string.format("%s didn't even get to say hello.", Rivals.name(o.client)))
            end_meet("keep")
        elseif gone or dead then
            if dead then
                people.forget(o.client)
                if away < 30 then
                    add_heat(12)
                end
            end
            say(o.name .. " is not buying anything now")
            end_meet("keep")
        elseif P.dead then
            end_meet("walk")
        elseif P.wanted > 0 and away < 40 then
            card(o.name, pick(LINES.wanted))
            people.annoy(o.client, -5, "warned")
            end_meet("flee")
        elseif meet.stage == "driving" then
            Deal.drive(dt, away)
        elseif meet.stage == "stroll" then
            Deal.stroll(dt, away)
        elseif meet.stage == "waiting" then
            if (away < (if P.in_car then 5.5 else 3.5) and P.speed < 2.5) or (Rivals.hostile(o) and away < 7 and not P.in_car) then
                greet()
            elseif meet.left <= 0 or away > 160 then
                say(if o.rival then "Somebody was watching you" else o.name .. " got tired of waiting")
                people.annoy(o.client, -5, "stood")
                end_meet("walk")
            else
                guide_client(dt, away)
            end
        elseif away > 8 or meet.left <= 0 then
            walk_away()
        end
    elseif meet.stage == "peace" then
        Rivals.step_peace(gone, dead, away)
    elseif meet.stage == "short" or meet.stage == "runner" then
        Short.step(dt, gone, dead, away)
    elseif meet.stage == "robbery" then
        if gone or dead then
            note("They won't be robbing anyone else.")
            people.burn(o.client, if dead then "killed" else "refused", goods_text(o.items))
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
            meet.down = down
            meet.beaten, meet.left = true, math.max(meet.left, 60)
            log("thief is down: " .. down)
            note(string.format("%s is down. Walk up to take back %s.", o.name, goods_text(meet.taken)))
        end
        if meet.beaten and not P.dead and (away < 5 or (gone and (meet.last_away or 99) < 15)) then
            recover(if dead then "dead" else meet.down)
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
            people.burn(o.client, "robbed", goods_text(n))
            note(string.format("They took %s off you.", goods_text(n)))
            end_meet("walk")
        elseif gone or ped_down(ped, meet.ignore) then
            S.xp += 40
            people.burn(o.client, if dead then "killed" else "beaten", goods_text(o.items))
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
            Rivals.won(o.client)
            end_meet("walk")
        elseif (meet.seen_wanted and P.wanted == 0) or meet.left <= 0 then
            S.xp += 50
            note("You shook them. Lie low for a while.")
            if dead then
                people.burn(o.client, "killed", "")
            else
                Rivals.lost(o.client)
            end
            end_meet(if gone or dead then "keep" else "walk")
        elseif not gone and not ped_down(ped, meet.ignore) then
            step_arrest(dt, away)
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

local function bribe_cost()
    return round5(400 + S.heat * 25)
end

local function step_business(dt)
    market.left -= dt
    if market.left <= 0 then
        turn_market()
    end
    Deal.step(dt)
    Anim.step(dt)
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
            people.annoy(order.client, -8, "stood")
            drop_order()
        elseif distance(order.x, order.y) < 45 then
            -- They only come once you have stopped, not while you are driving past.
            if not order.near then
                order.near = true
                note(string.format("This is the spot. Stop here and wait for %s.", order.name))
            end
            order.still = if P.speed < 1 then (order.still or 0) + dt else 0
            if order.still >= ARRIVE_STILL_S then
                spawn_client(order)
            end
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
    Rivals.step(dt)
    if P.wanted == 0 and not P.dead and not on_mission() and Rivals.comeback() then
        next_order = math.max(next_order, between(WALKUP_WAIT_S[1], WALKUP_WAIT_S[2]))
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
        local passerby = if o ~= nil and o.client.id == 0 and chance(PASSERBY_CHANCE) then find_passerby() else nil
        if passerby ~= nil then
            borrow_client(o, passerby)
        elseif o ~= nil then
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
    for _, c in people.contacts(20) do
        local likes = {}
        for _, id in c.likes do
            table.insert(likes, product_by_id[id].name)
        end
        table.insert(clients, { c.name, math.floor(c.trust), if c.burned then 1 else 0, c.deals, table.concat(likes, ", "), 1, c.id, people.past_text(c) })
    end
    if #clients == 0 then
        -- An app from before 0.2.0 that is still running needs at least one.
        clients[1] = { "Nobody yet", 0, 0, 0, "-", 0, 0, "" }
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
        stock = stock, clients = clients, rivals = Rivals.page(), stash = Stash.text(), stashes = #S.stashes,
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
        stop_meet_look()
        Deal.forget()
        Anim.forget()
        meet, order, loader, ditch = nil, nil, nil, nil
        Stash.forget()
        mode, post = "closed", nil
        cast:cleanup("delete")
        clear_route()
    end
    loaded_generation = generation
    S = if type(payload) == "string" then decode(payload) else new_state()
    save_generation = if why == "not_read" then nil else generation
    people.load()
    Rivals.loaded()
    log(string.format("save loaded: level %d, %d units, %d people (%s)", level(), stock_total(), #people.list,
        if why == "not_read" then "NOT READABLE, load it again" elseif type(payload) == "string" then "from this save" else "new"))
    publish()
end

-- In a function of its own, as a script may only have 200 locals.
local function main()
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

local function bribe()
    local price = bribe_cost()
    if S.heat < 10 then
        say("You're not hot enough to bother")
    elseif save_generation == nil or not save() then
        say("Save not ready. Nothing charged")
    elseif not pay(price) then
        say(string.format("You need $%d in cash", price))
    else
        S.heat = math.max(0, S.heat - 40)
        save()
        cash_notice(-price, "to make it go away")
        say("Somebody lost your file")
    end
end

local function text_client(id)
    local c = nil
    for _, p in people.list do
        if p.id == id then
            c = p
        end
    end
    if c == nil then
        say("You don't have their number")
    elseif c.burned then
        say("That number is dead")
    elseif mode ~= "open" then
        say("Open for business first")
    elseif order ~= nil or meet ~= nil then
        say("Finish this deal first")
    elseif c.trust < 35 then
        say("They don't trust you enough yet")
    elseif not new_order(c) then
        say("You have nothing they want")
    end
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
                people.annoy(order.client, -8, "stood")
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
    elseif P.ready and verb == "drop" and PRODUCTS[math.floor((tonumber(number) or 0) / 1e6)] then
        Stash.drop(PRODUCTS[math.floor(tonumber(number) / 1e6)].id, tonumber(number) % 1e6)
    elseif P.ready and verb == "call" and tonumber(number) then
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
    if P.ready then
        Offer.step(dt)
        Stash.step(dt)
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
        stop_meet_look()
        close_menu()
        Offer.hide()
        Deal.forget()
        Anim.forget()
        Stash.forget()
    end
end)

publish()
log("ready")
end
main()
