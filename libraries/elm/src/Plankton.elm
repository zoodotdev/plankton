-- Generated from targets/elm/registry/Plankton.elm.in and GenerateNative.lean.
module Plankton exposing
    ( Error(..)
    , Extension(..)
    , Factory(..)
    , InstanceId
    , Registry
    , acquisitionOrder
    , collect
    , configure
    , empty
    , get
    , mountedStates
    , instance
    , replace
    , update
    )

import Dict exposing (Dict)
import Set exposing (Set)


type Extension state contribution
    = Binding contribution
    | Mount (Factory state contribution)


{-| A stable key names one factory definition. Dependencies are acquired before
construction and are available by key.
-}
type Factory state contribution
    = Factory
        { key : String
        , dependencies : List (Factory state contribution)
        , create :
            Dict String InstanceId
            ->
                Result
                    String
                    { state : state
                    , children : List (Extension state contribution)
                    }
        }


{-| Identifies one mount of a factory within a registry's history.
-}
type InstanceId
    = InstanceId String Int


type Error
    = Cycle String
    | ConstructionFailed String String
    | InstanceMissing InstanceId


type alias Mounted state contribution =
    { id : InstanceId
    , factory : Factory state contribution
    , state : state
    , children : List (Extension state contribution)
    }


{-| The published graph. Reconciliation builds a new graph and returns it only
on success. A retained factory keeps its state and children.
-}
type Registry state contribution
    = Registry
        { roots : List (Extension state contribution)
        , mounted : Dict String (Mounted state contribution)
        , registered : List String
        , contributions : List contribution
        , nextId : Int
        }


empty : Registry state contribution
empty =
    Registry { roots = [], mounted = Dict.empty, registered = [], contributions = [], nextId = 0 }


{-| Dependencies receive their instance IDs before their consumers.
Retained factories keep both their IDs and their captured dependencies.
-}
acquisitionOrder : Registry state contribution -> List String
acquisitionOrder (Registry current) =
    current.registered


mountedStates : Registry state contribution -> Dict String state
mountedStates (Registry current) =
    Dict.map (\_ mounted -> mounted.state) current.mounted


instance : String -> Registry state contribution -> Maybe InstanceId
instance key (Registry registry) =
    Dict.get key registry.mounted |> Maybe.map .id


get : InstanceId -> Registry state contribution -> Maybe state
get id (Registry registry) =
    find id registry.mounted |> Maybe.map .state


update : InstanceId -> (state -> state) -> Registry state contribution -> Result Error (Registry state contribution)
update ((InstanceId key _) as id) change (Registry registry) =
    find id registry.mounted
        |> Result.fromMaybe (InstanceMissing id)
        |> Result.map
            (\mounted ->
                Registry { registry | mounted = Dict.insert key { mounted | state = change mounted.state } registry.mounted }
            )


{-| A Facet projects its own inputs from the ordered contributions and combines
them. Sources can read current state through the supplied instance lookup.
-}
collect :
    ((InstanceId -> Maybe state) -> contribution -> Maybe input)
    -> (List input -> output)
    -> Registry state contribution
    -> output
collect project combine ((Registry registry) as current) =
    registry.contributions
        |> List.filterMap (project (\id -> get id current))
        |> combine


find : InstanceId -> Dict String (Mounted state contribution) -> Maybe (Mounted state contribution)
find ((InstanceId key _) as id) mounted =
    case Dict.get key mounted of
        Just candidate ->
            if candidate.id == id then
                Just candidate

            else
                Nothing

        Nothing ->
            Nothing


type alias Draft state contribution =
    { mounted : Dict String (Mounted state contribution)
    , newest : List String
    , reversedContributions : List contribution
    , nextId : Int
    }


construct ((Factory definition) as factory) draft =
    let
        dependencyIds =
            definition.dependencies
                |> List.filterMap
                    (\(Factory dependency) ->
                        Dict.get dependency.key draft.mounted
                            |> Maybe.map (\mounted -> ( dependency.key, mounted.id ))
                    )
                |> Dict.fromList
    in
    definition.create dependencyIds
        |> Result.mapError (ConstructionFailed definition.key)
        |> Result.map
            (\created ->
                let
                    mounted =
                        { id = InstanceId definition.key draft.nextId
                        , factory = factory
                        , state = created.state
                        , children = created.children
                        }
                in
                ( mounted
                , { draft
                    | mounted = Dict.insert definition.key mounted draft.mounted
                    , newest = definition.key :: draft.newest
                    , nextId = draft.nextId + 1
                  }
                )
            )


-- Generated from Plankton's Lean models.
configure : List (Extension state contribution) -> Registry state contribution -> Result Error (Registry state contribution)
configure roots (Registry registry) =
    visitAll registry.mounted Set.empty roots
        { mounted = Dict.empty, newest = [], reversedContributions = [], nextId = registry.nextId }
        |> Result.map
            (\draft ->
                Registry
                    { roots = roots
                    , mounted = draft.mounted
                    , registered =
                        List.filter (\key -> Dict.member key draft.mounted) registry.registered
                            ++ List.reverse draft.newest
                    , contributions = List.reverse draft.reversedContributions
                    , nextId = draft.nextId
                    }
            )


replace : InstanceId -> List (Extension state contribution) -> Registry state contribution -> Result Error (Registry state contribution)
replace ((InstanceId key _) as id) children (Registry registry) =
    find id registry.mounted
        |> Result.fromMaybe (InstanceMissing id)
        |> Result.andThen
            (\owner ->
                configure registry.roots
                    (Registry { registry | mounted = Dict.insert key { owner | children = children } registry.mounted })
            )


-- Ancestors can already be mounted while their children are being built.
-- A completed dependency can be skipped only outside that active path.
visitDependencies previous ancestors dependencies draft =
    let
        step ((Factory definition) as dependency) current =
            if Dict.member definition.key current.mounted && not (Set.member definition.key ancestors) then
                Ok current

            else
                visit previous ancestors (Mount dependency) current
    in
    List.foldl (\dependency -> Result.andThen (step dependency)) (Ok draft) dependencies


visitAll :
    Dict String (Mounted state contribution)
    -> Set String
    -> List (Extension state contribution)
    -> Draft state contribution
    -> Result Error (Draft state contribution)
visitAll previous ancestors extensions draft =
    List.foldl
        (\extension result -> Result.andThen (visit previous ancestors extension) result)
        (Ok draft)
        extensions


visit :
    Dict String (Mounted state contribution)
    -> Set String
    -> Extension state contribution
    -> Draft state contribution
    -> Result Error (Draft state contribution)
visit previous ancestors extension draft =
    case extension of
        Binding contribution ->
            Ok { draft | reversedContributions = contribution :: draft.reversedContributions }

        Mount ((Factory requested) as factory) ->
            if Set.member requested.key ancestors then
                Err (Cycle requested.key)

            else if Dict.member requested.key draft.mounted then
                Ok draft

            else
                let
                    retained =
                        Dict.get requested.key previous

                    ((Factory definition) as selected) =
                        retained |> Maybe.map .factory |> Maybe.withDefault factory

                    path =
                        Set.insert definition.key ancestors
                in
                visitDependencies previous path definition.dependencies draft
                    |> Result.andThen (acquire selected retained)
                    |> Result.andThen
                        (\( mounted, withInstance ) ->
                            visitAll previous path mounted.children withInstance
                        )


acquire :
    Factory state contribution
    -> Maybe (Mounted state contribution)
    -> Draft state contribution
    -> Result Error ( Mounted state contribution, Draft state contribution )
acquire ((Factory definition) as factory) retained draft =
    case retained of
        Just mounted ->
            Ok ( mounted, { draft | mounted = Dict.insert definition.key mounted draft.mounted } )

        Nothing ->
            construct factory draft
