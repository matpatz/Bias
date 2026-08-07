type CharacterSet = {[number]: string}
type RandomStringLength = number
type RandomStringResult = string

local CHARACTERS: CharacterSet = {"a","b","c","d","e","f","g","h","i","j","k","l","m","n","o","p","q","r","s","t","u","v","w","x","y","z","0","1","2","3","4","5","6","7","8","9"}

local function getRandomString(length: RandomStringLength?): RandomStringResult
	local finalLength: number = length or 8
	local result: {string} = {}

	for i: number = 1, finalLength do
		local index: number = math.random(1, #CHARACTERS)
		local char: string = CHARACTERS[index]
		table.insert(result, char)
	end

	local output: string = table.concat(result, "")
	return output
end

local myRandomString: RandomStringResult = getRandomString(12)
print(myRandomString)
