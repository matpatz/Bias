local g = {}

if g and false then
	for _, item in next, g do
		if item.ClassName == "Ugc" then
			break
		else
			print(item:GetDebugId())
		end
	end
elseif 1 == 1 then
	if 1+1 == 2 then
		print("yay")
	end
end