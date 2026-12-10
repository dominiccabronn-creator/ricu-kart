class_name TrackData
## Track definitions: centerline control points [x, y, z] (closed loop), theme and pickups.
## Pickup positions are fractions (0..1) of the lap and lateral offsets in metres.

const TRACKS := [
	{
		"name": "Plaja Însorită", "theme": "beach", "music": "beach", "width": 16.0,
		"pts": [[0,0,0],[0,0,-60],[10,1,-110],[50,3,-140],[100,5,-130],[130,4,-90],[120,2,-40],[90,0,-20],[70,0,10],[90,1,50],[130,3,70],[140,5,120],[100,6,160],[40,4,150],[-10,2,130],[-40,0,90],[-30,0,40]],
		"boxes": [0.16, 0.44, 0.7, 0.93],
		"pads": [[0.06, 0.0], [0.3, 4.0], [0.55, -4.0], [0.8, 3.5]],
		"fruit": [[0.1, 0, 0], [0.22, -4, 4], [0.36, 3, 3], [0.5, -3, -3], [0.62, 0, 0], [0.76, -4, 2], [0.88, 3, -3]],
	},
	{
		"name": "Templul din Junglă", "theme": "jungle", "music": "jungle", "width": 15.0,
		"pts": [[0,0,0],[0,0,-50],[-20,1,-95],[-70,3,-115],[-125,4,-95],[-145,3,-45],[-125,1,0],[-85,0,15],[-55,4,45],[-55,10,85],[-30,9,125],[25,4,140],[75,6,125],[95,3,80],[75,0,45],[35,0,40],[12,0,30]],
		"boxes": [0.13, 0.4, 0.66, 0.9],
		"pads": [[0.05, 0.0], [0.47, 0.0], [0.6, -3.5], [0.84, 3.0]],
		"fruit": [[0.08, 0, 0], [0.2, -3, 3], [0.33, 3, -3], [0.47, 0, 0], [0.58, -3, -3], [0.72, 3, 3], [0.86, 0, 0]],
	},
	{
		"name": "Vulcanul Fierbinte", "theme": "volcano", "music": "volcano", "width": 15.0,
		"pts": [[0,0,0],[0,0,-70],[30,2,-120],[90,6,-135],[140,10,-105],[150,12,-45],[120,10,0],[80,6,12],[62,3,52],[92,2,100],[62,5,150],[0,7,162],[-52,5,132],[-62,2,82],[-32,0,40]],
		"boxes": [0.15, 0.42, 0.68, 0.92],
		"pads": [[0.07, 3.0], [0.33, -3.0], [0.57, 0.0], [0.82, 0.0]],
		"fruit": [[0.11, 0, 0], [0.25, -3, 3], [0.38, 0, 0], [0.52, 3, -3], [0.64, 0, 0], [0.78, -3, 3], [0.88, 2, 2]],
	},
	{
		"name": "Ghețarul Strălucitor", "theme": "ice", "music": "ice", "width": 16.0,
		"pts": [[0,0,0],[0,0,-60],[-30,1,-105],[-85,3,-108],[-118,5,-65],[-98,7,-15],[-125,6,38],[-95,4,88],[-35,4,102],[0,8,140],[60,9,132],[92,5,82],[66,2,42],[26,0,36]],
		"boxes": [0.14, 0.41, 0.67, 0.9],
		"pads": [[0.06, 0.0], [0.36, 3.5], [0.62, -3.5], [0.82, 0.0]],
		"fruit": [[0.1, 0, 0], [0.23, 3, -3], [0.35, -3, -3], [0.5, 0, 0], [0.6, 3, 3], [0.74, -3, 3], [0.87, 0, 0]],
		"grip": 0.82,
	},
]

const THEMES := {
	"beach": {"trees": ["PalmTree_1", "PalmTree_2", "PalmTree_3", "PalmTree_4", "PalmTree_5"], "tree_h": [7.0, 11.0], "bushes": ["Bush_Flowers", "Bush_Small_Flowers", "Bush_Small", "Bush"], "rocks": ["Rock_1", "Rock_2", "Rock_3", "Rock_4", "Rock_5"], "cover": ["Grass_Large", "Grass_Small", "Flower_1_Clump", "Flower_3_Clump", "Flower_5_Clump"], "tint": "ffffff", "rock_tint": "e8dcc8", "snow": 0.0, "road_tex": "dense_sand", "ground_tex": "sparse_grass", "rock_tex": "aerial_rocks_02", "shore_tex": "coast_sand_02",
		"sky_top": "2d8fe0", "sky_hor": "bfe9ff", "fog": "cfeeff", "sun": "fff0cf", "sun_e": 1.25, "amb": 0.55,
		"ground": ["62b843", "4fa236", "7ccc55"], "road": ["dcb57c", "c9a06a", "ead0a0"], "skirt": ["a97c4c", "8a6038", "c09060"],
		"liquid": "water", "liq_col": ["0f72b8", "37c5e0"], "decor": ["palm", "palm", "palm", "bush", "rock"], "wall": "ffffff", "wall2": "e5392b"},
	"jungle": {"trees": ["NormalTree_1", "NormalTree_2", "NormalTree_3", "NormalTree_4", "NormalTree_5", "BirchTree_1", "PalmTree_2"], "tree_h": [8.0, 14.0], "bushes": ["Bush_Large", "Bush_Large_Flowers", "Plant_Flowers", "Bush"], "rocks": ["Rock_1", "Rock_3", "Rock_5"], "cover": ["Grass_Large", "Grass_Large", "Flower_2_Clump", "Flower_4_Clump", "Plant_2"], "tint": "e8ffe0", "rock_tint": "b8c8a8", "snow": 0.0, "road_tex": "stony_dirt_path", "ground_tex": "leafy_grass", "rock_tex": "aerial_rocks_02", "shore_tex": "stony_dirt_path",
		"sky_top": "3a9bd6", "sky_hor": "d9f0d0", "fog": "c9e6c4", "sun": "fff4d6", "sun_e": 1.1, "amb": 0.5,
		"ground": ["3f9a35", "2f7d2a", "58b046"], "road": ["8f7556", "7a6247", "a8906e"], "skirt": ["7a7466", "5f5a50", "938c7c"],
		"liquid": "water", "liq_col": ["1f6b5c", "4fb59a"], "decor": ["jtree", "jtree", "palm", "fern", "pillar", "bush"], "wall": "a39c88", "wall2": "6e8f3a"},
	"volcano": {"trees": ["DeadTree_1", "DeadTree_2", "DeadTree_3", "DeadTree_4", "DeadTree_5"], "tree_h": [5.0, 9.0], "bushes": [], "rocks": ["Rock_1", "Rock_2", "Rock_3", "Rock_4", "Rock_5"], "cover": [], "tint": "5a4440", "rock_tint": "4a3c3a", "snow": 0.0, "road_tex": "dark_rock_02", "ground_tex": "dark_rock", "rock_tex": "dark_rock", "shore_tex": "dark_rock_02",
		"sky_top": "3b1d3a", "sky_hor": "f0804a", "fog": "9a4a3a", "sun": "ffb070", "sun_e": 1.0, "amb": 0.45,
		"ground": ["4a3a36", "35292a", "5e4a42"], "road": ["5a5250", "484140", "6c6360"], "skirt": ["3a2f2d", "2a2120", "4c3e3a"],
		"liquid": "lava", "liq_col": ["ff4a10", "ffc030"], "decor": ["vrock", "vrock", "crystal", "deadtree"], "wall": "2a2a2a", "wall2": "ff8a1f"},
	"ice": {"trees": ["PineTree_1", "PineTree_2", "PineTree_3", "PineTree_4", "PineTree_5"], "tree_h": [7.0, 13.0], "bushes": ["Bush_Small", "Bush"], "rocks": ["Rock_1", "Rock_2", "Rock_3", "Rock_4", "Rock_5"], "cover": [], "tint": "d8ecff", "rock_tint": "c8d8ea", "snow": 1.0, "road_tex": "snow_02", "ground_tex": "snow_field_aerial", "rock_tex": "aerial_rocks_02", "shore_tex": "snow_02",
		"sky_top": "6aa8e8", "sky_hor": "f0f8ff", "fog": "e8f2ff", "sun": "ffffff", "sun_e": 1.15, "amb": 0.6,
		"ground": ["eef4fb", "d8e4f0", "ffffff"], "road": ["b9cfe6", "a5bfdb", "d2e2f2"], "skirt": ["9fb6cf", "8aa3bf", "b8cde0"],
		"liquid": "ice", "liq_col": ["5aa6d8", "bfe8ff"], "decor": ["pine", "pine", "snowrock", "icecrystal", "snowman"], "wall": "ffffff", "wall2": "2f7de0"},
}
