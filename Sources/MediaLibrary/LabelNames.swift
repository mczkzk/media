/// Japanese names for what Vision recognizes. Carried over from Media Viewer.
enum LabelNames {
    static func japanese(_ label: String) -> String? { names[label] }

    private static let names: [String: String] = {
        var names: [String: String] = [:]
        for line in list.split(separator: "\n") {
            let parts = line.split(separator: ":")
            for label in parts[1].split(separator: " ") { names[String(label)] = String(parts[0]) }
        }
        return names
    }()

    // A list and not a dictionary, which would take the compiler long.
    private static let list = """
    空:sky
    青空:blue_sky
    夜空:night_sky
    雲:cloud cloudy
    夕焼け:sunset sunset_sunrise
    朝焼け:sunrise
    山:mountain
    丘:hill
    海:ocean sea water_body
    ビーチ:beach shore
    湖:lake
    川:river creek waterways
    滝:waterfall
    水:water liquid
    雪:snow frozen
    雨:rain
    嵐:storm
    吹雪:blizzard
    霧:fog haze
    虹:rainbow
    森:forest jungle
    木:tree branch evergreen sequoia eucalyptus_tree oak_tree
    紅葉:maple_tree
    ヤシの木:palm_tree
    柳:willow
    植物:plant vegetation decorative_plant
    花:flower blossom flower_arrangement bouquet begonia carnation dahlia daisy dandelion cornflower marigold petunia poinsettia snapdragon clover holly mistletoe
    バラ:rose
    ひまわり:sunflower
    菊:chrysanthemum
    チューリップ:tulip
    蘭:orchid
    ユリ:lily
    水仙:daffodil
    草:grass foliage shrub ferns moss ivy
    庭:garden greenhouse
    野原:field land
    砂漠:desert sand_dune
    火山:volcano
    島:island
    岩:rock rocks cliff megalith
    砂:sand
    太陽:sun
    氷:ice
    自然木:wood_natural
    渓谷:canyon
    湿地:wetland
    どんぐり:acorn
    オーロラ:aurora
    竹:bamboo
    盆栽:bonsai
    サボテン:cactus
    洞窟:cave
    天体:celestial_body celestial_body_other moon
    間欠泉:geyser
    氷河:glacier iceberg
    溶岩:lava embers
    稲妻:lightning
    雷雨:thunderstorm
    竜巻:tornado
    巣:nest birdhouse beehive
    果樹園:orchard
    池:pond
    海藻:seaweed
    麦:wheat grain
    マングローブ:mangrove
    サンゴ礁:coral_reef
    種:seed
    藁:straw_hay
    構造物:structure
    建物:building
    家:house domicile house_single
    マンション:apartment
    高層ビル:skyscraper
    寺社:temple shrine
    教会:church
    城:castle
    遺跡:ruins
    橋:bridge
    アーチ:arch
    塔:tower clock_tower belltower
    ドーム:dome
    ピラミッド:pyramid
    記念碑:monument obelisk
    彫刻:statue sculpture gargoyle
    ステンドグラス:stained_glass
    噴水:fountain
    柵:fence
    壁:wall
    屋根:roof
    階段:stairs escalator
    入口:door portal
    窓:window
    バルコニー:balcony deck patio pergola
    トンネル:tunnel
    納屋:barn
    東屋:gazebo
    煙突:chimney smokestack
    ダム:dam
    イグルー:igloo
    灯台:lighthouse
    桟橋:pier
    ポーチ:porch
    小屋:shed silo
    造船所:shipyard
    風車:windmill wind_turbine
    水車:watermill
    ボートハウス:boathouse
    舷窓:porthole
    屋外:outdoor
    屋内:indoor interior_room
    都市:urban
    田舎:rural agriculture farm vineyard rice_field
    街並み:city cityscape
    通り:street sidewalk crosswalk alley
    道路:road highway path trail road_other dirt_road
    公園:park
    遊び場:playground
    プール:pool swimming_pool jacuzzi
    スタジアム:stadium arena bleachers
    空港:airport
    駅:train_station station railroad track_rail
    レストラン:restaurant
    バー:bar
    クラブ:nightclub
    店:shop store storefront interior_shop market
    美術館:museum gallery
    学校:school classroom
    病院:hospital
    ジム:health_club
    オフィス:office conference cubicle
    ホテル:hotel
    部屋:room living_room dining_room kitchen_room bathroom_room
    キッチン:kitchen kitchen_countertop
    浴室:bathroom bath washbasin bathroom_faucet
    寝室:bedroom
    図書館:library bookshelf
    劇場:auditorium theater
    水族館:aquarium
    動物園:zoo
    遊園地:amusement_park ferris_wheel carousel
    駐車場:parking_lot
    エレベーター:elevator
    港:dock harbour
    車道:driveway
    ガレージ:garage hangar
    地下室:cellar
    カジノ:casino
    サーカス:circus carnival fairground
    航空ショー:airshow
    ATM:atm
    マンホール:manhole
    リンク:rink
    人物:person people
    大人:adult
    十代:teen
    顔:face portrait
    赤ちゃん:baby infant
    子供:child kid
    群衆:crowd
    自撮り:selfie
    結婚式:bride groom wedding wedding_dress
    パーティー:party celebration
    卒業式:graduation
    パレード:parade
    パフォーマンス:entertainer singer performance
    ブライズメイド:bridesmaid
    ピエロ:clown
    動物:animal mammal
    犬:dog basset basenji beagle bichon bulldog chihuahua collie corgi dachshund dalmatian doberman german_shepherd greyhound husky malamute malinois mastiff newfoundland pitbull pomeranian poodle pug retriever ridgeback rottweiler schnauzer setter sheepdog spaniel terrier vizsla weimararer irish_wolfhound jack_russell_terrier australian_shepherd bernese_mountain saint_bernard hound canine weimaraner
    猫:cat adult_cat feline
    子猫:kitten
    鳥:bird gull pigeon cockatoo dove heron hummingbird parakeet parrot pelican peregrine puffin raven sandpiper sparrow stork toucan vulture woodpecker
    ペンギン:penguin
    フクロウ:owl
    白鳥:swan
    鷲:eagle
    フラミンゴ:flamingo
    クジャク:peacock
    魚:fish puffer_fish salmon angelfish clownfish goldfish guppy lionfish mackerel seabass snapper sunfish swordfish trout anchovy sardine
    鯉:koi
    サメ:shark
    マグロ:tuna
    エイ:stingray
    バラクーダ:barracuda
    馬:horse equestrian saddle
    虫:insect bug
    蝶:butterfly
    ペット:pet
    鹿:deer
    牛:cow
    ラクダ:camel
    リャマ:llama
    象:elephant
    パンダ:panda
    サイ:rhinoceros
    げっ歯類:rodent
    貝:shellfish oyster clam conch mussel scallop
    カニ:crab
    海鮮:seafood
    有蹄類:ungulates
    ライオン:lion
    虎:tiger
    チーター:cheetah
    ヒョウ:leopard
    ワニ:alligator_crocodile crocodile
    アリ:ant
    クモ:arachnid spider
    節足動物:arthropods
    アナグマ:badger
    フジツボ:barnacle
    クマ:bear
    ハチ:bee beekeeping
    野牛:bison boar
    ヤマネコ:bobcat cougar lynx
    毛虫:caterpillar
    ムカデ:centipede millipede
    頭足類:cephalopod
    イルカ・クジラ:cetacean dolphin whale
    トカゲ:chameleon gecko iguana lizard monitor_lizard
    小動物:chinchilla ferret gerbil hamster
    オオカミ:coyote_wolf
    ロバ:donkey
    トンボ:dragonfly
    ヘラジカ:elk moose
    キツネ:fox
    カエル:frog toad
    カタツムリ:gastropod snail
    キリン:giraffe
    ヤギ:goat
    ゴリラ:gorilla
    ハリネズミ:hedgehog
    カバ:hippopotamus
    ハイエナ:hyena
    クラゲ:jellyfish
    カンガルー:kangaroo
    コアラ:koala
    テントウムシ:ladybug
    キツネザル:lemur
    ロブスター:lobster
    有袋類:marsupial
    軟体動物:mollusk
    蛾:moth
    タコ:octopus
    ダチョウ:ostrich
    カワウソ:otter
    豚:pig
    プレーリードッグ:prairie_dog
    ヤマアラシ:porcupine
    ヘビ:python snake snake_other rattlesnake
    ウサギ:rabbit
    アライグマ:raccoon
    猛禽類:raptor
    ネズミ:rat
    爬虫類:reptile
    フンコロガシ:scarab
    サソリ:scorpion
    タツノオトシゴ:seahorse
    アザラシ:seal sealion
    貝殻:seashell
    羊:sheep
    エビ:shrimp
    スカンク:skunk
    ナメクジ:slug
    クモの巣:spiderweb
    リス:squirrel
    ヒトデ:starfish
    カメ:tortoise turtle
    セイウチ:walrus
    ミミズ:worm
    シマウマ:zebra
    ウニ:urchin
    恐竜:dinosaur
    食べ物:food meal
    飲み物:drink beverage juice
    果物:fruit berry citrus_fruit apple banana mango peach strawberry raspberry lemon lime kiwi
    野菜:vegetable lettuce tomato broccoli corn potato carrot cucumber asparagus
    デザート:dessert sweet frozen_dessert ice_cream
    ケーキ:cake birthday_cake wedding_cake cheesecake muffin cake_regular
    パン:bread baked_goods croissant white_bread
    肉:meat steak poultry sausage
    寿司:sushi roe
    ラーメン:ramen
    パスタ:spaghetti pasta
    天ぷら:tempura
    ごはん:rice
    スープ:soup
    サラダ:salad arugula
    サンドイッチ:sandwich hotdog
    ハンバーガー:hamburger
    フライ:fries
    卵:egg yolk fried_egg scrambled_eggs omelet
    料理:stir_fry cooking
    揚げ物:falafel springroll
    調味料:wasabi seasonings condiment herb cilantro sesame
    コーヒー:coffee
    酒:wine alcohol beer liquor red_wine white_wine sparkling_wine tequila
    お菓子:candy chocolate
    クッキー:cookie
    箸:chopsticks
    前菜:antipasti
    アボカド:avocado
    ベーコン:bacon
    ベーグル:bagel
    バクラヴァ:baklava
    豆:bean green_beans edamame
    牛肉:beef
    ビーツ:beet
    ビリヤニ:biryani
    ビスケット:biscotti biscuit
    ベリー:blackberry blueberry cranberry
    ブラウニー:brownie
    ブルスケッタ:bruschetta
    タピオカ:bubble_tea tapioca_pearls
    ブリトー:burrito
    バター:butter
    キャンディ:candy_cane candy_other lollipop popsicle
    メロン:cantaloupe honeydew melon
    スイカ:watermelon
    カプレーゼ:caprese
    キャラメル:caramel
    ナッツ:cashew macadamia pecan pistachio peanut nut almond
    キャセロール:casserole
    カリフラワー:cauliflower
    セロリ:celery
    シリアル:cereal oatmeal
    チーズ:cheese
    チェリー:cherry
    栗:chestnut
    ガム:chewing_gum
    チョコチップ:chocolate_chip
    ハーブ:chives dill rosemary lemongrass turmeric spice
    カクテル:cocktail margarita martini mojito sangria
    ココナッツ:coconut
    コーヒー豆:coffee_bean
    コールスロー:coleslaw
    クレープ:crepe
    カップケーキ:cupcake
    カレー:curry
    大根:daikon
    ドーナツ:donut
    餃子:dumpling gyoza wonton
    ドリアン:durian
    ナス:eggplant
    イチジク:fig
    プリン:flan
    フォンデュ:fondue
    フライドチキン:fried_chicken
    フルーツケーキ:fruitcake
    ニンニク:garlic
    ジンジャーブレッド:gingerbread
    ブドウ:grape
    グレープフルーツ:grapefruit
    ローストチキン:grilled_chicken rotisserie
    ワカモレ:guacamole
    グアバ:guava
    ピーマン:habanero jalapeno bell_pepper pepper_veggie
    ハム:ham salami pepperoni
    蜂蜜:honey
    フムス:hummus
    ゼリー:jello jelly
    串焼き:kebab satay souvlaki
    コールラビ:kohlrabi
    ネギ:leek
    ライチ:lychee rambutan mangosteen
    みかん:mandarine
    オレンジ:oranges
    マシュマロ:marshmallow
    マッツァ:matzo
    ミートボール:meatball
    キノコ:mushroom
    マスタード:mustard
    ナン:naan pita tortilla
    メキシカン:nachos quesadilla taco
    ネクタリン:nectarine
    タマネギ:onion
    パエリア:paella
    パンケーキ:pancake waffle
    パパイヤ:papaya
    パッションフルーツ:passionfruit
    ペストリー:pastry
    エンドウ豆:pea
    梨:pear
    柿:persimmon
    漬物:pickle
    パイ:pie
    ピエロギ:pierogi
    パイナップル:pineapple
    ピザ:pizza
    プラム:plum
    ザクロ:pomegranate
    ポップコーン:popcorn
    プレッツェル:pretzel
    プディング:pudding
    かぼちゃ:pumpkin
    キヌア:quinoa
    ラディッシュ:radish
    ルバーブ:rhubarb
    リゾット:risotto
    サモサ:samosa
    ザワークラウト:sauerkraut
    スコーン:scone
    シャワルマ:shawarma
    スムージー:smoothie
    ソーダ:soda
    スフレ:souffle
    スペアリブ:spareribs
    ホウレン草:spinach
    スターフルーツ:starfruit
    シュトゥルーデル:strudel
    タブーレ:tabbouleh
    タフィー:taffy
    タパス:tapas
    タロイモ:taro
    お茶:tea_drink
    照り焼き:teriyaki
    ティラミス:tiramisu
    ヨーグルト:yogurt
    ズッキーニ:zucchini
    杏:apricot
    アーティチョーク:artichoke
    ミルクシェイク:milkshake
    貝料理:shellfish_prepared
    角砂糖:sugar_cube
    ひまわりの種:sunflower_seeds
    テーブル:table
    食器:tableware plate bowl cup mug drinking_glass utensil spoon fork knife cutting_board
    調理器具:cookware pot_cooking stove grill brick_oven oven grater ladle spatula whisk rolling_pin pan steamer_cookware
    ケーキスタンド:cakestand
    ボトル:bottle wine_bottle
    家具:furniture
    椅子:chair armchair folding_chair swivel_chair chair_other seat stool high_chair bench
    ソファ:sofa
    寝椅子:chaise
    ベッド:bed bedding pillow
    机:desk
    棚:cabinet closet
    カーテン:curtain
    照明:lamp chandelier lamppost spotlight
    額縁:frame
    インテリア:housewares decoration
    暖炉:fireplace
    ストロー:straw_drinking
    花瓶:vase
    車:car automobile vehicle suv convertible jeep limousine sportscar
    乗り物:conveyance
    電車:train train_real streetcar monorail
    バス:bus van motorhome
    トラック:truck
    救急車:ambulance
    飛行機:airplane aircraft
    船:boat ship watercraft cruise_ship sailboat speedboat houseboat canoe rowboat barge
    自転車:bicycle bike cycling tricycle
    バイク:motorcycle scooter atv
    タイヤ:tire wheel rim
    カート:cart shopping_cart wheelbarrow stroller wagon
    人力車:rickshaw
    重機:bulldozer backhoe forklift tractor crane_construction
    チャイルドシート:car_seat
    エンジン:engine_vehicle
    ゴーカート:go_kart
    マスト:mast
    オール:oar
    ロープウェイ:cableway chairlift tramway
    消防車:firetruck
    ヘリコプター:helicopter
    パトカー:police_car
    ロケット:rocket
    トレーラー:semi_truck
    スノーモービル:snowmobile
    潜水艦:submarine_water
    軍艦:warship
    ヨット:yacht
    ファッション:clothing fashion textile
    着物:kimono
    服:jacket hoodie suit tuxedo gown costume sari lab_coat military_uniform safety_vest jeans swimsuit bathrobe cloak poncho wetsuit leotard kilt
    帽子:hat headgear baseball_hat sunhat beanie fedora hardhat cowboy_hat sombrero
    靴:shoes footwear sneaker sandal boot ski_boot high_heel loafer moccasin
    眼鏡:eyeglasses sunglasses goggles
    アクセサリー:scarf necktie bib apron
    かばん:purse backpack luggage suitcase bag paper_bag
    傘:umbrella
    ジュエリー:jewelry
    タトゥー:tattoo henna
    ヘルメット:helmet
    蝶ネクタイ:bowtie
    フィン:flipper
    スケート靴:ice_skates
    靴下:sock
    イヤーマフ:earmuffs
    手袋:glove glove_other mitten
    スポーツ:sport sports sports_equipment recreation
    音楽:concert music musical_instrument speakers_music drum bongo_drum organ_instrument orchestra
    ダンス:dance dancing breakdancing samba
    祭り:festival matsuri
    式典:ceremony
    花火:fireworks pyrotechnics sparkler
    爆竹:firecracker
    旅行:travel
    ハイキング:hiking
    キャンプ:camping tent
    水泳:swimming watersport
    日光浴:sunbathing
    ウィンタースポーツ:skiing winter_sport ski_equipment snowboarding snowboard sledding sled skating ice_skating
    ロッククライミング:rock_climbing
    サーフィン:surfing
    釣り:fishing
    球技:ballgames baseball tennis racquet
    ゲーム:games chess foosball
    運動:workout athletics
    アーチェリー:archery
    バドミントン:badminton
    バレエ:ballet ballet_dancer
    バスケ:basketball
    ベリーダンス:bellydance
    ビリヤード:billiards
    ボディボード:bodyboard
    ボウリング:bowling
    格闘技:boxing kickboxing martial_arts
    バンジー:bungee
    チアリーディング:cheerleading
    クリケット:cricket_sport
    ダイビング:diving scuba snorkeling
    乗馬:dressage jockey_horse
    フェンシング:fencing_sport
    サッカー:football soccer
    フリスビー:frisbee
    ゴルフ:golf golf_ball golf_club golf_course
    体操:gymnastics
    ホッケー:hockey
    フラダンス:hula
    ハードル:hurdle
    ジェットスキー:jetski
    ジャグリング:juggling
    カラオケ:karaoke
    カヤック:kayak rafting
    水上スポーツ:kiteboarding windsurfing wakeboarding
    モータースポーツ:motocross motorsport nascar grand_prix formula_one_car
    ペイントボール:paintball
    スカイスポーツ:parasailing parachute hangglider skydiving
    卓球:ping_pong
    ポロ:polo
    ロデオ:rodeo bullfighting
    ラグビー:rugby
    スケボー:skateboard skateboarding skatepark
    ソフトボール:softball
    スカッシュ:squash_sport
    相撲:sumo
    サーフボード:surfboard
    トランポリン:trampoline
    バレーボール:volleyball waterpolo
    レスリング:wrestling
    ヨガ:yoga
    狩猟:hunting
    アクロバット:acrobat
    ジェットコースター:rollercoaster
    砂の城:sandcastle
    遊具:seesaw swing_playground slide_toy
    DJ:deejay
    ボール:ball
    バット:baseball_bat
    パック:puck
    パット:putt
    ローラースケート:rollerskates rollerskating
    スコアボード:scoreboard
    表彰台:podium
    夜:night nighttime
    昼:daytime
    ゴールデンアワー:golden_hour
    暗い:dark darkness
    明るい:bright light
    火:fire flame
    スマートフォン:phone smartphone
    パソコン:computer laptop computer_monitor computer_keyboard
    画面:screen monitor television
    カメラ:camera optical_equipment tripod
    電子機器:consumer_electronics circuit_board
    家電:electric_fan appliance refrigerator blender juicer microwave dishwasher toaster toaster_oven kitchen_oven kitchen_faucet kitchen_sink laundry_machine vacuum
    ドローン:drone_machine
    ヘッドホン:headphones
    機械:machine
    パソコン周辺機器:computer_mouse computer_tower gamepad joystick
    キーパッド:keypad
    アコーディオン:accordion
    金管楽器:brass_music
    チェロ:cello
    クラリネット:clarinet
    フルート:flute
    ギター:guitar
    ハープ:harp
    マイク:microphone
    ピアノ:piano
    サックス:saxophone
    弦楽器:string_instrument
    タンバリン:tambourine
    トロンボーン:trombone
    トランペット:trumpet
    チューバ:tuba
    ウクレレ:ukulele
    バイオリン:violin
    木管楽器:woodwind
    木琴:xylophone
    本:book printed_page
    時計:clock watch timepiece dial hourglass sundial stopwatch
    看板:sign banner billboards street_sign
    旗:flag flagpole
    アート:art painting artwork illustrations graffiti
    おもちゃ:toy stuffed_animals vehicle_toy blocks figurine train_toy
    プレゼント:gift present
    書類:document paper receipt ticket map calendar envelope passport magazine newspaper
    風船:balloon
    気球:balloon_hotair
    ろうそく:candle candlestick
    クリスマス:christmas_tree christmas_decoration christmas
    ハロウィン:halloween
    手書き:handwriting chalkboard whiteboard
    折り紙:origami
    地球儀:globe
    トロフィー:trophy
    メダル:medal
    文房具:pen office_supplies
    お金:money coin currency
    ロープ:rope cord
    ライフジャケット:lifejacket lifesaver
    スクリーンショット:screenshot
    容器:container basket_container bucket crate carton cardboard_box decanter jug jar kettle teapot thermos
    そろばん:abacus
    工具:axe hammer mallet screwdriver wrench pliers power_saw chainsaw tool
    ダンベル:barbell dumbbell
    樽:barrel keg
    望遠鏡:binoculars telescope
    ボードゲーム:board_game backgammon dice domino jigsaw puzzles play_card poker roulette
    ブリーフケース:briefcase
    ほうき:broom mop
    檻:cage
    電卓:calculator
    計測器具:caliper measuring_tape
    メディア:cassette cd diskette record media
    図表:chart diagram flipchart
    カード:checkbook credit_card coupon
    タバコ:cigar cigarette smoking_item
    洗濯物:clothesline clothespin
    コンパス:compass
    コルク抜き:corkscrew
    ベビーベッド:crib cradle
    ダーツ:dartboard
    人形:doll puppet
    龍舞:dragon_parade
    イースターエッグ:easter_egg
    懐中電灯:flashlight
    ギフトカード:gift_card red_envelope
    ハンモック:hammock
    水タバコ:hookah
    裁縫:iron_clothing sewing
    ジャック・オ・ランタン:jack_o_lantern
    凧:kite
    ランタン:lantern
    リード:leash
    ナンバープレート:license_plate
    電球:light_bulb
    ライター:lighter matches
    マスク:mask gas_mask
    医療:medicine stethoscope syringe crutch stretcher
    メガホン:megaphone
    顕微鏡:microscope
    ネズミ捕り:mousetrap
    園芸:mower sprinkler watering_can rake
    画材:paintbrush easel
    公衆電話:payphone
    貯金箱:piggybank
    パイプ:pipe
    プリンター:printer
    プロペラ:propeller
    滑車:pulley winch ratchet gears
    サンタクロース:santa_claus
    かかし:scarecrow
    ハサミ:scissors
    骸骨:skeleton skull
    雪遊び:snowball snowman snowshoe
    ソーラーパネル:solar_panel
    オーディオ:stereo turntable
    付箋:sticky_note
    剣:sword
    計器:tachometer dashboard thermostat thermometer
    水槽:terrarium fishtank fishbowl
    ティアラ:tiara
    工具箱:toolbox
    ゴミ箱:trash_can
    ルームランナー:treadmill
    タイプライター:typewriter
    ビデオゲーム:videogame
    財布:wallet
    体重計:weight_scale
    リース:wreath
    毛糸:yarn
    消火栓:hydrant
    消火器:extinguisher
    信号機:traffic_light
    鐘:bell
    郵便受け:mailbox
    金床:anvil
    蹄鉄:horseshoe
    ポール:pole pylon
    袋:sack
    化粧道具:cosmetic_tool
    ミラーボール:disco_ball
    交通安全設備:road_safety_equipment
    素材:material
    木材:wood_processed
    レンガ:brick
    ガラス:raw_glass
    水玉:polka_dots
    風景:landscape
    景色:scenery
    パノラマ:panorama
    抽象:abstract
    テクスチャ:texture
    パターン:pattern
    カラフル:colorful
    モノクロ:black_and_white monochrome
    ぼけ:blurry blur
    接写:closeup macro
    空撮:aerial
    水中:underwater
    反射:reflection
    影:shadow
    シルエット:silhouette
    対称:symmetric symmetry
    レトロ:vintage retro
    雪景色:snow_covered
    墓:grave
    ランゴリ:rangoli
    ジオラマ:diorama
    シャワー:shower
    トイレ:toilet_seat
    赤ちゃん用品:diaper pacifier
    車椅子:wheelchair
    """
}
