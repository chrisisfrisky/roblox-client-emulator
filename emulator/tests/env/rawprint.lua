local rp = print

Mock.shims = {
	[print] = function(...)
		rp("#", ...)
	end,
}