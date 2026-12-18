#requires -Version 5.1
function Get-RandomGameChoice($Library) {
    $entry = $Library[(Get-Random -Minimum 0 -Maximum $Library.Count)]
    $craft = Get-Random -Minimum 1 -Maximum ($entry.craft_count + 1)
    $name = ([string]$entry.name -split ' / ', 2)[0]
    $hints = @()
    if ($craft -gt ($entry.craft_count - $entry.hidden_count)) { $hints += '隐藏' }
    $number = $craft
    if ($entry.craft_players) {
        $player = $entry.craft_players[$craft - 1]
        $hints += ('{0}P限定' -f $player)
        if ($entry.craft_count -gt 2) {
            $number = @($entry.craft_players[0..($craft - 1)] | Where-Object { $_ -eq $player }).Count
        }
    }
    $suffix = if ($hints.Count) { '（' + ($hints -join '，') + '）' } else { '' }
    [pscustomobject]@{ game = $entry; craft = $craft; text = ('今天玩：{0}，{1}号{2}{3}' -f $name, $number, $entry.craft_unit, $suffix) }
}
