#!/usr/bin/env python3
"""Builds data/lang/<code>_names.json: Urdu and Spanish names for every
block, item, creature and dimension. Names are put together from parts
(material + thing) so new tools or woods only need a word or two here.
Run: python3 tools/lang/make_names.py names.txt  (one English name a line;
tests/test_translations.gd lists any name that is still missing)."""
import json, sys, os

# ---- materials: (urdu oblique form, spanish) --------------------------------
MAT = {
    "Wooden": ("لکڑی", "madera"), "Stone": ("پتھر", "piedra"),
    "Copper": ("تانبے", "cobre"), "Iron": ("لوہے", "hierro"),
    "Gold": ("سونے", "oro"), "Diamond": ("ہیرے", "diamante"),
    "Emerald": ("زمرد", "esmeralda"), "Abyssite": ("ابیسائٹ", "abisita"),
}
# thing: (urdu noun, urdu genitive, spanish noun)
TOOL = {
    "Pickaxe": ("کدال", "کی", "Pico"), "Axe": ("کلہاڑی", "کی", "Hacha"),
    "Shovel": ("بیلچہ", "کا", "Pala"), "Sword": ("تلوار", "کی", "Espada"),
    "Hoe": ("کھرپا", "کا", "Azada"), "Helmet": ("خود", "کا", "Casco"),
    "Chestplate": ("زرہ", "کی", "Peto"), "Leggings": ("پتلون", "کی", "Grebas"),
    "Boots": ("جوتے", "کے", "Botas"),
}
WOOD = {
    "Oak": ("بلوط", "roble"), "Birch": ("برچ", "abedul"), "Spruce": ("صنوبر", "abeto"),
    "Jungle": ("جنگلی درخت", "jungla"), "Acacia": ("ببول", "acacia"),
    "Dark Oak": ("گہرے بلوط", "roble oscuro"), "Cherry": ("چیری", "cerezo"),
    "Mangrove": ("مینگروو", "mangle"), "Skywood": ("آسمانی لکڑی", "madera celeste"),
}
WOOD_PART = {
    "Log": ("تنا", "کا", "Tronco"), "Planks": ("تختے", "کے", "Tablones"),
    "Leaves": ("پتے", "کے", "Hojas"), "Stairs": ("سیڑھیاں", "کی", "Escaleras"),
    "Slab": ("سل", "کی", "Losa"), "Fence": ("باڑ", "کی", "Valla"),
    "Door": ("دروازہ", "کا", "Puerta"),
}
# Stone-like blocks used as "<X> Stairs" / "<X> Slab": (urdu oblique, spanish 'de ...')
STONE = {
    "Cobblestone": ("روڑی پتھر", "adoquín"), "Stone": ("پتھر", "piedra"),
    "Stone Bricks": ("پتھر کی اینٹوں", "ladrillos de piedra"),
    "Bricks": ("اینٹوں", "ladrillos"), "Sandstone": ("ریتلے پتھر", "arenisca"),
    "Dark Bricks": ("کالی اینٹوں", "ladrillos oscuros"),
    "Mossy Cobblestone": ("کائی والے روڑی پتھر", "adoquín musgoso"),
}
ORE = {  # what the ore gives: (urdu oblique, spanish)
    "Coal": ("کوئلے", "carbón"), "Copper": ("تانبے", "cobre"), "Iron": ("لوہے", "hierro"),
    "Gold": ("سونے", "oro"), "Glowdust": ("چمک دھول", "polvo brillante"),
    "Lapis": ("لاجورد", "lapislázuli"), "Diamond": ("ہیرے", "diamante"),
    "Emerald": ("زمرد", "esmeralda"), "Ember Quartz": ("انگاری کوارٹز", "cuarzo de ascua"),
    "Ember Glowdust": ("انگاری چمک دھول", "polvo brillante de ascua"),
    "Skyshard": ("آسمانی کرچ", "fragmento celeste"),
}
COLOUR = {  # urdu adjective (before noun), spanish adjective (after noun, by gender m/f)
    "White": ("سفید", "blanco", "blanca"), "Red": ("سرخ", "rojo", "roja"),
    "Blue": ("نیلا", "azul", "azul"), "Yellow": ("پیلا", "amarillo", "amarilla"),
    "Pink": ("گلابی", "rosa", "rosa"), "Orange": ("نارنجی", "naranja", "naranja"),
    "Brown": ("بھورا", "marrón", "marrón"),
}
CORAL = {"Tube": ("نلکی", "tubo"), "Brain": ("دماغ", "cerebro"),
         "Fire": ("آگ", "fuego"), "Horn": ("سینگ", "cuerno")}
# animals whose meat is raw/cooked: (urdu, spanish)
MEAT = {
    "Mossback": ("کائی پشت", "lomo de musgo"), "Woolhorn": ("اون سینگ", "cuernolana"),
    "Bristleboar": ("کانٹے دار سؤر", "jabalí cerdoso"), "Hopkit": ("پھدکو", "saltarín"),
    "Pebblehen": ("کنکر مرغی", "gallina guijarro"), "Silverfin": ("چاندی پر", "aleta plateada"),
    "Ember Carp": ("انگاری کارپ", "carpa de ascua"), "Egg": ("انڈا", "huevo"),
}
POTION = {
    "Healing": ("شفا", "curación"), "Regeneration": ("بحالی", "regeneración"),
    "Swiftness": ("تیزی", "rapidez"), "Strength": ("طاقت", "fuerza"),
    "Fire Guard": ("آگ سے حفاظت", "protección ígnea"),
    "Night Sight": ("رات کی نظر", "visión nocturna"),
    "Water Breathing": ("پانی میں سانس", "respiración acuática"),
}

# ---- names that follow no pattern: english -> (urdu, spanish) ----------------
WORDS = {
    "Stone": ("پتھر", "Piedra"), "Deepstone": ("گہرا پتھر", "Piedra profunda"),
    "Dirt": ("مٹی", "Tierra"), "Grass Block": ("گھاس کا بلاک", "Bloque de hierba"),
    "Cobblestone": ("روڑی پتھر", "Adoquín"), "Sand": ("ریت", "Arena"),
    "Red Sand": ("سرخ ریت", "Arena roja"), "Gravel": ("بجری", "Grava"),
    "Clay": ("چکنی مٹی", "Arcilla"), "Mud": ("کیچڑ", "Barro"),
    "Snow Block": ("برف کا بلاک", "Bloque de nieve"), "Ice": ("برف", "Hielo"),
    "Packed Ice": ("سخت برف", "Hielo compacto"), "Snow Cover": ("برف کی تہہ", "Capa de nieve"),
    "Bedrock": ("بنیادی چٹان", "Roca madre"), "Bricks": ("اینٹیں", "Ladrillos"),
    "Stone Bricks": ("پتھر کی اینٹیں", "Ladrillos de piedra"), "Glass": ("شیشہ", "Vidrio"),
    "Crafting Table": ("دستکاری کی میز", "Mesa de trabajo"),
    "Terracotta": ("پکی مٹی", "Terracota"), "Glow Lamp": ("روشن چراغ", "Lámpara brillante"),
    "Tall Grass": ("لمبی گھاس", "Hierba alta"), "Fern": ("فرن", "Helecho"),
    "Dead Bush": ("سوکھی جھاڑی", "Arbusto seco"), "Bamboo": ("بانس", "Bambú"),
    "Snowy Grass Block": ("برفیلی گھاس", "Hierba nevada"), "Podzol": ("پوڈزول مٹی", "Podsol"),
    "Coarse Dirt": ("کھردری مٹی", "Tierra gruesa"), "Sandstone": ("ریتلا پتھر", "Arenisca"),
    "Red Sandstone": ("سرخ ریتلا پتھر", "Arenisca roja"), "Cactus": ("تھوہر", "Cactus"),
    "Fungal Turf": ("پھپھوندی والی زمین", "Césped fúngico"),
    "Red Mushroom": ("سرخ کھمبی", "Seta roja"), "Brown Mushroom": ("بھوری کھمبی", "Seta marrón"),
    "Red Mushroom Cap": ("سرخ کھمبی کی چھتری", "Sombrero de seta roja"),
    "Brown Mushroom Cap": ("بھوری کھمبی کی چھتری", "Sombrero de seta marrón"),
    "Mushroom Stem": ("کھمبی کا تنا", "Tallo de seta"), "Moss Block": ("کائی کا بلاک", "Bloque de musgo"),
    "Mossy Cobblestone": ("کائی والا روڑی پتھر", "Adoquín musgoso"), "Basalt": ("بسالٹ", "Basalto"),
    "Obsidian": ("آتش فشانی شیشہ", "Obsidiana"), "Magma Block": ("لاوا بلاک", "Bloque de magma"),
    "Calcite": ("کیلسائٹ", "Calcita"), "Glimmer Crystal": ("جھلملاتا بلور", "Cristal centelleante"),
    "Gloom Moss": ("اداس کائی", "Musgo lúgubre"), "Cinderstone": ("راکھ پتھر", "Piedra de ceniza"),
    "Ashsand": ("راکھ ریت", "Arena de ceniza"), "Abyssal Debris": ("گہرائی کا ملبہ", "Restos abisales"),
    "Ember Lantern": ("انگاری لالٹین", "Farol de ascua"), "Dark Bricks": ("کالی اینٹیں", "Ladrillos oscuros"),
    "Sky Grass": ("آسمانی گھاس", "Hierba celeste"), "Skystone": ("آسمانی پتھر", "Piedra celeste"),
    "Cloud": ("بادل", "Nube"), "Pale Stone": ("پھیکا پتھر", "Piedra pálida"),
    "Void Crystal": ("خلا کا بلور", "Cristal del vacío"), "Cobweb": ("مکڑی کا جالا", "Telaraña"),
    "Furnace": ("بھٹی", "Horno"), "Chest": ("صندوق", "Cofre"), "Torch": ("مشعل", "Antorcha"),
    "Tilled Soil": ("جتی ہوئی مٹی", "Tierra arada"), "Bed": ("بستر", "Cama"),
    "Anvil": ("اہرن", "Yunque"), "Enchanting Table": ("جادو کی میز", "Mesa de encantamientos"),
    "Brewing Stand": ("شربت کا اسٹینڈ", "Soporte de pociones"),
    "Bucket": ("بالٹی", "Cubo"), "Water Bucket": ("پانی کی بالٹی", "Cubo de agua"),
    "Lava Bucket": ("لاوے کی بالٹی", "Cubo de lava"), "Rot Flesh": ("سڑا گوشت", "Carne podrida"),
    "Bone": ("ہڈی", "Hueso"), "Arrow": ("تیر", "Flecha"), "Blast Spores": ("دھماکا بیج", "Esporas explosivas"),
    "Silk Thread": ("ریشمی دھاگا", "Hilo de seda"), "Feather": ("پر", "Pluma"),
    "Speckled Egg": ("چتکبرا انڈا", "Huevo moteado"), "Silverfin": ("چاندی پر مچھلی", "Aleta plateada"),
    "Ember Carp": ("انگاری کارپ", "Carpa de ascua"), "Glowgill": ("چمکیلے گلپھڑے", "Branquia brillante"),
    "Stick": ("ڈنڈی", "Palo"), "Coal": ("کوئلہ", "Carbón"), "Charcoal": ("لکڑی کا کوئلہ", "Carbón vegetal"),
    "Copper Ingot": ("تانبے کی سلاخ", "Lingote de cobre"), "Iron Ingot": ("لوہے کی سلاخ", "Lingote de hierro"),
    "Gold Ingot": ("سونے کی سلاخ", "Lingote de oro"), "Diamond": ("ہیرا", "Diamante"),
    "Emerald": ("زمرد", "Esmeralda"), "Lapis": ("لاجورد", "Lapislázuli"),
    "Glowdust": ("چمک دھول", "Polvo brillante"), "Ember Quartz": ("انگاری کوارٹز", "Cuarzo de ascua"),
    "Skyshard": ("آسمانی کرچ", "Fragmento celeste"), "Brick": ("اینٹ", "Ladrillo"),
    "Sungrain Seeds": ("سورج دانے کے بیج", "Semillas de grano solar"),
    "Sungrain": ("سورج دانہ", "Grano solar"), "Abyssite Scrap": ("ابیسائٹ کے ٹکڑے", "Chatarra de abisita"),
    "Abyssite Ingot": ("ابیسائٹ کی سلاخ", "Lingote de abisita"), "Gloom Shard": ("اندھیرے کی کرچ", "Esquirla lúgubre"),
    "Umbral Beacon": ("سایہ مینار", "Faro umbral"), "Builder's Wand": ("معمار کی چھڑی", "Varita de constructor"),
    "Paper": ("کاغذ", "Papel"), "Compass": ("قطب نما", "Brújula"), "Map": ("نقشہ", "Mapa"),
    "Wooden Boat": ("لکڑی کی کشتی", "Barca de madera"),
    "Overworld Bow": ("اوپری دنیا کی کمان", "Arco del mundo superior"), "Skylands Bow": ("آسمانی کمان", "Arco celeste"),
    "Diamond Bow": ("ہیرے کی کمان", "Arco de diamante"), "Emerald Bow": ("زمرد کی کمان", "Arco de esmeralda"),
    "Ember Arrow": ("انگاری تیر", "Flecha de ascua"), "Frost Arrow": ("برفیلا تیر", "Flecha de escarcha"),
    "Saddle": ("زین", "Silla de montar"), "Duskpaw": ("شام پنجہ", "Garra crepuscular"),
    "Galloper": ("سرپٹ دوڑ", "Galopante"),
    "Glowdust Trail": ("چمک دھول کی لکیر", "Rastro de polvo brillante"), "Lever": ("لیور", "Palanca"),
    "Stone Button": ("پتھر کا بٹن", "Botón de piedra"), "Stone Pressure Plate": ("پتھر کی دباؤ پلیٹ", "Placa de presión de piedra"),
    "Glowdust Block": ("چمک دھول کا بلاک", "Bloque de polvo brillante"), "Signal Lamp": ("اشارہ چراغ", "Lámpara de señal"),
    "Signal Lamp (lit)": ("روشن اشارہ چراغ", "Lámpara de señal (encendida)"), "Pusher": ("دھکیلنے والا", "Empujador"),
    "Pusher Head": ("دھکیلنے والے کا سر", "Cabeza de empujador"),
    "Brinegrass": ("کھاری گھاس", "Hierba salobre"), "Tidewrack": ("جوار بیل", "Alga de marea"),
    "Glowpolyp": ("چمکتا مرجان", "Pólipo brillante"), "Driftlamp": ("بہتا چراغ", "Lámpara a la deriva"),
    "Drift Gel": ("بہتی جیلی", "Gel a la deriva"), "Murk Scale": ("گدلا چھلکا", "Escama turbia"),
    "Roasted Tidewrack": ("بھنی جوار بیل", "Alga de marea asada"), "Tide Helm": ("جوار خود", "Yelmo de marea"),
    "Swimfins": ("تیراکی کے پر", "Aletas de nado"),
    "Glowdust Relay": ("چمک دھول ریلے", "Relé de polvo brillante"),
    "Glowdust Relay (on)": ("چمک دھول ریلے (چالو)", "Relé de polvo brillante (encendido)"),
    "Glowdust Inverter": ("چمک دھول الٹانے والا", "Inversor de polvo brillante"),
    "Glowdust Inverter (on)": ("چمک دھول الٹانے والا (چالو)", "Inversor de polvo brillante (encendido)"),
    "Clinging Pusher": ("چپکنے والا دھکیلنے والا", "Empujador adherente"),
    "Treasure Map": ("خزانے کا نقشہ", "Mapa del tesoro"),
    "Tidestone": ("سمندری پتھر", "Piedra de marea"), "Tidestone Bricks": ("سمندری پتھر کی اینٹیں", "Ladrillos de piedra de marea"),
    "Tide Lantern": ("سمندری لالٹین", "Farol de marea"),
    "Driftbell": ("بہتی گھنٹی", "Campana a la deriva"), "Murkfang": ("گدلا دانت", "Colmillo turbio"),
    "Apple": ("سیب", "Manzana"), "Roasted Mushroom": ("بھنی کھمبی", "Seta asada"),
    "Sungrain Loaf": ("سورج دانے کی روٹی", "Pan de grano solar"), "Cooked Egg": ("پکا انڈا", "Huevo cocido"),
    "Sweetroot": ("میٹھی جڑ", "Raíz dulce"), "Roasted Sweetroot": ("بھنی میٹھی جڑ", "Raíz dulce asada"),
    "Fishing Rod": ("مچھلی پکڑنے کی ڈور", "Caña de pescar"), "Rift Striker": ("دراڑ چقماق", "Chispero de grieta"),
    "Hollow Crown": ("کھوکھلا تاج", "Corona hueca"), "Glass Bottle": ("شیشے کی بوتل", "Botella de vidrio"),
    "Water Bottle": ("پانی کی بوتل", "Botella de agua"),
    "Cooked Silverfin": ("پکی چاندی پر مچھلی", "Aleta plateada cocinada"),
    "Cooked Ember Carp": ("پکی انگاری کارپ", "Carpa de ascua cocinada"),
    # creatures
    "Woolhorn": ("اون سینگ", "Cuernolana"), "Bristleboar": ("کانٹے دار سؤر", "Jabalí cerdoso"),
    "Hopkit": ("پھدکو", "Saltarín"), "Pebblehen": ("کنکر مرغی", "Gallina guijarro"),
    "Slagbrute": ("کھنگر دیو", "Bruto de escoria"), "Cinderwisp": ("انگارہ روح", "Fatuo de ceniza"),
    "Frostling": ("پالا بونا", "Escarchín"), "Gloomstalker": ("اندھیرا شکاری", "Acechador sombrío"),
    "Wayfolk": ("راہ گیر", "Caminantes"), "The Hollow King": ("کھوکھلا بادشاہ", "El Rey Hueco"),
    "Rotwalker": ("سڑیل چلتا", "Caminante podrido"), "Bonecaster": ("ہڈی تیرانداز", "Lanzahuesos"),
    "Fusebloom": ("بارودی پھول", "Flor mecha"), "Skitterling": ("رینگو", "Correteador"),
    "Mossback": ("کائی پشت", "Lomo de musgo"),
    # dimensions
    "Overworld": ("اوپری دنیا", "Mundo superior"), "Emberdeep": ("انگار گہرائی", "Brasahonda"),
    "Skylands": ("آسمانی زمینیں", "Tierras celestes"), "Hollow Reach": ("کھوکھلی وسعت", "Confín hueco"),
    # tool words used in messages ("needs ... pickaxe")
    "pickaxe": ("کدال", "pico"), "axe": ("کلہاڑی", "hacha"), "shovel": ("بیلچہ", "pala"),
    "sword": ("تلوار", "espada"), "hoe": ("کھرپا", "azada"),
}


def build(name):
    if name in WORDS:
        return WORDS[name]
    w = name.split(" ")
    last = w[-1]
    head = " ".join(w[:-1])
    if last in TOOL and head in MAT:
        ur, gen, es = TOOL[last]
        return ("%s %s %s" % (MAT[head][0], gen, ur), "%s de %s" % (es, MAT[head][1]))
    if last in WOOD_PART and head in WOOD:
        ur, gen, es = WOOD_PART[last]
        return ("%s %s %s" % (WOOD[head][0], gen, ur), "%s de %s" % (es, WOOD[head][1]))
    if last in ("Stairs", "Slab") and head in STONE:
        ur, gen, es = WOOD_PART[last]
        return ("%s %s %s" % (STONE[head][0], gen, ur), "%s de %s" % (es, STONE[head][1]))
    if last == "Ore":
        deep = head.startswith("Deep ")
        mat = head[5:] if deep else head
        if mat in ORE:
            ur = "%s کی کچ دھات" % ORE[mat][0]
            es = "Mena de %s" % ORE[mat][1]
            if deep:
                ur = "گہری " + ur
                es += " profunda"
            return (ur, es)
    if last in ("Wool", "Terracotta", "Flower") and head in COLOUR:
        c = COLOUR[head]
        noun = {"Wool": ("اون", "Lana", 1), "Terracotta": ("پکی مٹی", "Terracota", 1),
                "Flower": ("پھول", "Flor", 1)}[last]
        adj = c[0]
        if adj.endswith("ا") and last in ("Wool", "Terracotta"):
            adj = adj[:-1] + "ی"  # feminine noun: نیلا -> نیلی
        return ("%s %s" % (adj, noun[0]), "%s %s" % (noun[1], c[2] if noun[2] else c[1]))
    if name.endswith("Coral Block") and w[0] in CORAL:
        return ("%s مونگے کا بلاک" % CORAL[w[0]][0], "Bloque de coral de %s" % CORAL[w[0]][1])
    if w[0] in ("Raw", "Cooked") and " ".join(w[1:]) in MEAT:
        m = MEAT[" ".join(w[1:])]
        if w[0] == "Raw":
            return ("%s کا کچا گوشت" % m[0], "Carne cruda de %s" % m[1])
        return ("%s کا پکا گوشت" % m[0], "Carne cocinada de %s" % m[1])
    if name.startswith("Potion of "):
        p = POTION.get(name[10:])
        if p:
            return ("%s کا شربت" % p[0], "Poción de %s" % p[1])
    return None


def main():
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
    names = [l.strip() for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
    names += list(WORDS.keys())
    out = {"ur": {}, "es": {}}
    missing = []
    for n in names:
        r = build(n)
        if r is None:
            missing.append(n)
            continue
        out["ur"][n], out["es"][n] = r
    for code in out:
        path = os.path.join(root, "data", "lang", "%s_names.json" % code)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(dict(sorted(out[code].items())), f, ensure_ascii=False, indent=1)
            f.write("\n")
    print("names:", len(out["ur"]), "missing:", missing)


if __name__ == "__main__":
    main()
