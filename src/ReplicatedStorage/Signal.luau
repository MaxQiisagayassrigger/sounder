--!strict
-- ReplicatedStorage/Signal.luau
--
-- The "tiny event class" from section 3.1. Written here rather than pulled
-- from the marketplace, because require(assetId) is banned.
--
-- Handlers fire synchronously in connection order. A handler that yields will
-- block the rest, which is deliberate: nothing in this game wants a signal to
-- silently reorder itself.

local Signal = {}
Signal.__index = Signal

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Class = {
	Connect: (self: Class, fn: (...any) -> ()) -> Connection,
	Once: (self: Class, fn: (...any) -> ()) -> Connection,
	Fire: (self: Class, ...any) -> (),
	DisconnectAll: (self: Class) -> (),
	Destroy: (self: Class) -> (),
}

type Internal = {
	_handlers: { { fn: (...any) -> (), connection: Connection } },
}

function Signal.new(): Class
	local self = setmetatable({ _handlers = {} }, Signal)
	return (self :: any) :: Class
end

function Signal:Connect(fn: (...any) -> ()): Connection
	local internal = (self :: any) :: Internal

	local connection = {
		Connected = true,
	} :: any

	function connection:Disconnect()
		if not connection.Connected then
			return
		end
		connection.Connected = false
		for i, entry in internal._handlers do
			if entry.connection == connection then
				table.remove(internal._handlers, i)
				break
			end
		end
	end

	table.insert(internal._handlers, { fn = fn, connection = connection })
	return connection :: Connection
end

function Signal:Once(fn: (...any) -> ()): Connection
	local connection: Connection
	connection = (self :: any):Connect(function(...)
		connection:Disconnect()
		fn(...)
	end)
	return connection
end

function Signal:Fire(...: any)
	local internal = (self :: any) :: Internal
	-- Iterate a copy: a handler is allowed to disconnect itself or others.
	local snapshot = table.clone(internal._handlers)
	for _, entry in snapshot do
		if entry.connection.Connected then
			entry.fn(...)
		end
	end
end

function Signal:DisconnectAll()
	local internal = (self :: any) :: Internal
	for _, entry in internal._handlers do
		entry.connection.Connected = false
	end
	table.clear(internal._handlers)
end

function Signal:Destroy()
	(self :: any):DisconnectAll()
end

return Signal
