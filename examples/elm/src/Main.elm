port module Main exposing (main)

import Plankton exposing (Extension(..))
import Plankton.Lease as Lease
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


status action =
    case action of
        Lease.Start ->
            "connected"

        Lease.Keep ->
            "still live"

        Lease.Stop ->
            "disconnected"

        Lease.Idle ->
            "offline"


publish ( scope, present, extensions ) ( registry, feed, messages ) =
    Plankton.configure extensions registry
        |> Result.map
            (\next ->
                let
                    ( updated, action ) =
                        Lease.move scope present feed

                    event =
                        if present then
                            " joins"

                        else
                            " leaves"

                    line =
                        scope ++ event ++ " | Solar feed " ++ status action

                    selected =
                        Plankton.collect (\_ notice -> Just notice) Policy.effective next
                in
                ( next, updated, messages ++ (line :: selected) )
            )


history =
    [ ( "Courtyard", True, [ seedSwap ] )
    , ( "Bike co-op", True, [ seedSwap, freeCharging ] )
    , ( "Courtyard", False, [ seedSwap ] )
    , ( "Bike co-op", False, [] )
    ]


main : Program () () Never
main =
    Platform.worker
        { init =
            \() ->
                case List.foldl (Result.andThen << publish) (Ok ( Plankton.empty, Lease.empty, [] )) history of
                    Ok ( _, _, messages ) ->
                        ( (), report messages )

                    Err _ ->
                        ( (), report [ "Configuration failed" ] )
        , update = \message _ -> never message
        , subscriptions = \_ -> Sub.none
        }
