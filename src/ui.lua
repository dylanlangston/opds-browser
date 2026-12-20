local UI = {}

local Text = dofile('src/ui/text.lua')
local Widgets = dofile('src/ui/widgets.lua')
local Header = dofile('src/ui/header.lua')
local Feedback = dofile('src/ui/feedback.lua')
local Canvas = dofile('src/ui/canvas.lua')

for _, part in ipairs({ Text, Widgets, Feedback, Canvas }) do
  for k, v in pairs(part) do
    UI[k] = v
  end
end

UI.header = Header.draw
UI.back_button = Header.button
UI.canvas = Canvas.proxy

return UI
