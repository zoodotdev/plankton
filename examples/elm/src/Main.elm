port module Main exposing (main)

import Plankton exposing (Extension(..))
import Plankton.Lease as Lease
import Plankton.Policy as Policy
import Platform


port report : List String -> Cmd msg


type alias Notice =
    ( Int, Maybe String, () -> Maybe String )


seedSwap : Extension (Lease.State () String) Notice
seedSwap =
    Binding ( 1, Just "marquee", \() -> Just "Seed swap in the courtyard" )


freeCharging : Extension (Lease.State () String) Notice
freeCharging =
    Binding ( 0, Just "marquee", \() -> Just "Surplus solar! Charge your bike for free" )


feed =
    Mount (Lease.factory "solar" "Solar feed connected" "Solar feed disconnected")


showBoard name items ( current, log ) =
    Lease.configure name items current
        |> Result.map
            (\( next, effects ) ->
                let
                    notices =
                        Lease.registry name next
                            |> Plankton.collect (\_ notice -> Just notice) Policy.effective
                in
                ( next, log ++ effects ++ [ name ++ " | " ++ String.join ", " notices ] )
            )


closeBoard name ( current, log ) =
    let
        ( next, effects ) =
            Lease.close name current
    in
    ( next, log ++ effects )


day =
    showBoard "Courtyard" [ feed, seedSwap ] ( Lease.session, [] )
        |> Result.andThen (showBoard "Bike co-op" [ feed, seedSwap, freeCharging ])
        |> Result.map (closeBoard "Courtyard")
        |> Result.andThen (showBoard "Bike co-op" [ feed, seedSwap ])
        |> Result.map (closeBoard "Bike co-op")


main : Program () () Never
main =
    Platform.worker
        { init =
            \() ->
                case day of
                    Ok ( _, messages ) ->
                        ( (), report messages )

                    Err _ ->
                        ( (), report [ "Configuration failed" ] )
        , update = \message _ -> never message
        , subscriptions = \_ -> Sub.none
        }
