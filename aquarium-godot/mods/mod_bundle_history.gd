extends RefCounted
## Legacy versions shipped before the loader recorded bundle ownership.
## Match all installed package members, not just the ID or version number.
const LEGACY := {
	"io.github.akachiina.aquarium_qol": [
		"eda0e6625296697f2259d57d6f0ca22dc4c4c711a67e359ee8ab96b14297424c:c6c1247bff40e30fdc13db93b8b40079c8c7a417e99c027002f520852ed609eb:88f3db4e6003d955eaba9b99c5e68463f69b20040ca24ee937e2599e24fc79de", # 0.7.1
		"59451dcfd980c527bcc30d9078e198cb13d8509216d1fc0e983ebb1abcf5242b:6f1618dfe0bb35be626f15bfcff34922b924f3720bc9c6d72ab67e490ce85e0a:88f3db4e6003d955eaba9b99c5e68463f69b20040ca24ee937e2599e24fc79de", # 0.7.2
	],
}


static func matches(id: String, fingerprint: String) -> bool:
	return fingerprint in LEGACY.get(id, [])
