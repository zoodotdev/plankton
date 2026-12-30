port module CheckLaws exposing (main)

import Dict
import Plankton exposing (Extension(..), Factory(..))
import Plankton.Lifecycle as Lifecycle
import Runtime


port report : Maybe String -> Cmd msg


type alias Input =
    { rank : Int, key : Maybe String, value : Int }


type alias Step =
    { action : String, value : Int, snapshot : Maybe Int }


type alias Cases =
    { facets : List { inputs : List Input, expected : List Int }
    , traces : List (List Step)
    , replacements : List Replacement
    , lifetimes : List { old : List Int, draft : List Int, success : Bool, visible : List Int }
    , subscription : Bool
    }


main : Program Cases () Never
main =
    Platform.worker
        { init = \cases -> ( (), report (check cases) )
        , update = \msg _ -> never msg
        , subscriptions = \_ -> Sub.none
        }


check cases =
    if cases.subscription then
        Just "Snapshot tests require a sampling platform"

    else if not checkRegistration then
        Just "Registration order changed on reuse or remount"

    else if not checkCleanupOrder then
        Just "Resource effects did not follow constructor dependencies"

    else if not checkOwnership then
        Just "Factory lifetime did not follow the graph"

    else if List.length cases.lifetimes /= 128 || not (List.all checkLifetime cases.lifetimes) then
        Just "Unexpected identity or snapshot during slot replacement"

    else
        case List.foldl checkFacet (Ok Plankton.empty) cases.facets of
            Err message ->
                Just message

            Ok _ ->
                case checkReplacements cases.replacements of
                    Err message ->
                        Just message

                    Ok _ ->
                        cases.traces
                            |> List.indexedMap checkTrace
                            |> List.filterMap identity
                            |> List.head


checkFacet test result =
    let
        project _ x =
            Just ( x.rank, x.key, \() -> Just x.value )

        compareValues registry =
            let
                actual =
                    Plankton.collect project Runtime.effective registry
            in
            if actual == test.expected then
                Ok registry

            else
                Err ("Expected " ++ describe test.expected ++ ", got " ++ describe actual)

        describe xs =
            "[" ++ String.join "," (List.map String.fromInt xs) ++ "]"
    in
    result
        |> Result.andThen
            (\graph ->
                Plankton.configure (List.map Binding test.inputs) graph
                    |> Result.mapError (always "Facet publication failed")
                    |> Result.andThen compareValues
            )


-- Sample after publication, including while absent. No callback is installed.
checkTrace index steps =
    let
        advance step graph =
            case step.action of
                "remove" ->
                    Plankton.configure [] graph

                "change" ->
                    case Plankton.instance "watcher" graph of
                        Nothing ->
                            Ok graph

                        Just id ->
                            Plankton.update id (always step.value) graph

                _ ->
                    let
                        owner =
                            Factory
                                { key = "watcher"
                                , dependencies = []
                                , create = \_ -> Ok { state = step.value, children = [] }
                                }
                    in
                    Plankton.configure [ Mount owner ] graph

        sample step result =
            result
                |> Result.andThen
                    (\graph -> advance step graph |> Result.mapError (always "publication failed"))
                |> Result.andThen
                    (\next ->
                        let
                            value =
                                Plankton.instance "watcher" next
                                    |> Maybe.andThen (\id -> Plankton.get id next)
                        in
                        if value == step.snapshot then
                            Ok next

                        else
                            Err ("incorrect snapshot after " ++ step.action)
                    )
    in
    case List.foldl sample (Ok Plankton.empty) steps of
        Ok _ ->
            Nothing

        Err message ->
            Just ("trace " ++ String.fromInt index ++ " " ++ message)


type alias Replacement =
    { revision : Int
    , children : Maybe (List Int)
    , labels : List Int
    , births : List Int
    , resolution : String
    }


type alias Graph =
    Plankton.Registry Int ( Int, Plankton.InstanceId )


viewer revision label =
    Factory
        { key = String.fromInt label
        , dependencies =
            [ Factory
                { key = "resource"
                , dependencies = []
                , create = \_ -> Ok { state = revision, children = [] }
                }
            ]
        , create =
            \deps ->
                Dict.get "resource" deps
                    |> Result.fromMaybe "missing resource"
                    |> Result.map (\id -> { state = label, children = [ Binding ( label, id ) ] })
        }


replace : Plankton.InstanceId -> Replacement -> Graph -> Result String Graph
replace owner test graph =
    case test.children of
        Nothing ->
            let
                broken =
                    Factory { key = "broken", dependencies = [], create = \_ -> Err "failed acquisition" }
            in
            case Plankton.replace owner [ Mount (viewer test.revision 2), Mount broken ] graph of
                Err (Plankton.ConstructionFailed "broken" "failed acquisition") ->
                    Ok graph

                _ ->
                    Err "expected failed acquisition"

        Just labels ->
            Plankton.replace owner (List.map (Mount << viewer test.revision) labels) graph
                |> Result.mapError (always "replacement failed")


verify owner test graph =
    let
        labels =
            Plankton.collect (\_ ( label, _ ) -> Just label) identity graph

        births =
            Plankton.collect (\read ( _, id ) -> read id) identity graph

        status =
            case Runtime.resolve labels of
                Runtime.Ready label ->
                    String.fromInt label

                Runtime.Missing ->
                    "missing"

                Runtime.Conflict _ ->
                    "conflict"
    in
    if Plankton.instance "slot" graph /= Just owner then
        Err "slot identity changed"

    else if (Plankton.instance "resource" graph == Nothing) /= List.isEmpty labels then
        Err "incorrect resource lifetime"

    else if labels /= test.labels || births /= test.births || status /= test.resolution then
        Err ("unexpected publication at " ++ String.fromInt test.revision)

    else
        Ok graph


checkReplacements tests =
    let
        area =
            Factory { key = "slot", dependencies = [], create = \_ -> Ok { state = 0, children = [] } }
    in
    case Plankton.configure [ Mount area ] Plankton.empty of
        Err _ ->
            Err "cannot mount slot"

        Ok graph ->
            case Plankton.instance "slot" graph of
                Nothing ->
                    Err "missing slot"

                Just owner ->
                    List.foldl
                        (\test acc ->
                            acc
                                |> Result.andThen (replace owner test)
                                |> Result.andThen (verify owner test)
                        )
                        (Ok graph)
                        tests


checkLifetime test =
    let
        child id =
            Mount
                (Factory
                    { key = String.fromInt id
                    , dependencies = []
                    , create = \_ -> Ok { state = id, children = [ Binding id ] }
                    }
                )

        owner =
            Factory
                { key = "area"
                , dependencies = []
                , create = \_ -> Ok { state = -1, children = List.map child test.old }
                }

        broken =
            Mount (Factory { key = "broken", dependencies = [], create = \_ -> Err "aborted" })

        draft =
            if test.success then
                List.map child test.draft

            else
                List.map child test.draft ++ [ broken ]

        verifySnapshot old current =
            let
                valid id =
                    let
                        lookup =
                            Plankton.instance (String.fromInt id)
                    in
                    case lookup current of
                        Nothing ->
                            not (List.member id test.visible)

                        Just token ->
                            List.member id test.visible
                                && Plankton.get token current == Just id
                                && (not (List.member id test.old) || lookup old == Just token)
            in
            Plankton.collect (\_ -> Just) identity current == test.visible
                && Plankton.instance "area" old == Plankton.instance "area" current
                && List.all valid [ 0, 1, 2 ]
    in
    case Plankton.configure [ Mount owner ] Plankton.empty of
        Err _ ->
            False

        Ok old ->
            case Plankton.instance "area" old of
                Nothing ->
                    False

                Just token ->
                    case Plankton.replace token draft old of
                        Ok current ->
                            test.success && verifySnapshot old current

                        Err (Plankton.ConstructionFailed "broken" "aborted") ->
                            not test.success && verifySnapshot old old

                        Err _ ->
                            False


checkOwnership =
    let
        feed =
            Lifecycle.resource "grid" "start" "stop"

        board name =
            Mount (Factory { key = name, dependencies = [ feed ], create = \_ -> Ok { state = Lifecycle.Local (), children = [] } })

        root =
            Mount (Factory { key = "slot", dependencies = [], create = \_ -> Ok { state = Lifecycle.Local (), children = [ board "a" ] } })

        broken =
            Mount (Factory { key = "broken", dependencies = [], create = \_ -> Err "aborted" })

        replaceBoards items ( current, previous ) =
            case Plankton.instance "slot" current of
                Nothing ->
                    Err (Plankton.ConstructionFailed "slot" "missing")

                Just id ->
                    Lifecycle.replace id items current
                        |> Result.map (\( next, effects ) -> ( next, previous ++ effects ))

        run =
            Lifecycle.configure [ root ] Plankton.empty
                |> Result.andThen (replaceBoards [ board "b" ])
                |> Result.andThen (replaceBoards [ board "a", board "b" ])
                |> Result.andThen (replaceBoards [])
                |> Result.andThen (replaceBoards [ board "a" ])
                |> Result.andThen (replaceBoards [])
                |> Result.map Tuple.second
    in
    case Lifecycle.configure [ root, broken ] Plankton.empty of
        Err (Plankton.ConstructionFailed "broken" "aborted") ->
            run == Ok [ "start", "stop", "start", "stop" ]

        _ ->
            False


checkCleanupOrder =
    let
        -- Alphabetical order cannot implement either traversal of this chain.
        grid =
            Lifecycle.resource "middle" "+grid" "-grid"

        consumer key name dependency =
            Factory
                { key = key
                , dependencies = [ dependency ]
                , create = \_ -> Ok { state = Lifecycle.Resource ("+" ++ name) ("-" ++ name), children = [] }
                }

        feed =
            consumer "a" "feed" grid

        board =
            consumer "z" "board" feed

        publish roots ( current, previous ) =
            Lifecycle.configure roots current
                |> Result.map (\( next, effects ) -> ( next, previous ++ effects ))
    in
    (publish [ Mount board ] ( Plankton.empty, [] )
        |> Result.andThen (publish [ Mount grid ])
        |> Result.andThen (publish [])
        |> Result.map Tuple.second
    )
        == Ok [ "+grid", "+feed", "+board", "-board", "-feed", "-grid" ]


checkRegistration =
    let
        child =
            Lifecycle.resource "child" "+child" "-child"

        parent =
            Factory
                { key = "parent"
                , dependencies = []
                , create = \_ -> Ok { state = Lifecycle.Local (), children = [ Mount child ] }
                }

        other =
            Lifecycle.resource "other" "+other" "-other"

        update roots =
            Plankton.configure roots
    in
    (update [ Mount parent, Mount other ] Plankton.empty
        |> Result.andThen (update [ Mount other, Mount parent ])
        |> Result.andThen
            (\current ->
                update [ Mount other ] current
                    |> Result.andThen (update [ Mount parent, Mount other ])
                    |> Result.map (\final -> ( Plankton.acquisitionOrder current, Plankton.acquisitionOrder final ))
            )
    )
        == Ok ( [ "parent", "child", "other" ], [ "other", "parent", "child" ] )
