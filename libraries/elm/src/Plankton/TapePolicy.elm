module Plankton.TapePolicy exposing (decide)

logFloor : Int -> Int
logFloor n =
    if n < 2 then 0 else 1 + logFloor (n // 2)

decide : Int -> Int -> Int -> Int -> Maybe Int
decide width here index prior =
    let
        next = if (3 * ((logFloor width) + 1)) < ((max 0 (here - index)) + (max 0 (index - here))) then (prior + (max 0 (((max 0 (here - index)) + (max 0 (index - here))) - (3 * ((logFloor width) + 1))))) else 0
    in
    if next < (max 0 ((2 * width) - 1)) then Just next else Nothing
