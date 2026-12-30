port module Main exposing (main)

import Plankton exposing (Extension(..))
import Plankton.Policy as Policy
import Platform


port report : List String -> Cmd msg


type alias Notice =
    ( Int, Maybe String, () -> Maybe String )


seedSwap : Extension () Notice
seedSwap =
    Binding ( 1, Just "marquee", \() -> Just "Seed swap in the courtyard" )


freeCharging : Extension () Notice
freeCharging =
    Binding ( 0, Just "marquee", \() -> Just "Surplus solar! Charge your bike for free" )


showNotices extensions ( registry, messages ) =
    Plankton.configure extensions registry
        |> Result.map
            (\next ->
                let
                    selected =
                        Plankton.collect (\_ notice -> Just notice) Policy.effective next
                in
                ( next, messages ++ [ String.join ", " selected ] )
            )


main : Program () () Never
main =
    Platform.worker
        { init =
            \() ->
                case List.foldl (Result.andThen << showNotices) (Ok ( Plankton.empty, [] )) [ [ seedSwap ], [ seedSwap, freeCharging ], [ seedSwap ] ] of
                    Ok ( _, messages ) ->
                        ( (), report messages )

                    Err _ ->
                        ( (), report [ "Configuration failed" ] )
        , update = \message _ -> never message
        , subscriptions = \_ -> Sub.none
        }
