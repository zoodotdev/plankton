module Plankton.Changes exposing (Cache, Entry(..), Rank(..), Splice, Work, empty, execute)

import Dict exposing (Dict)
import Set
import Plankton.Ranked as Ranked exposing (Key, Tree)


type Rank
    = Lowest | Low | Normal | High | Highest


type Entry a
    = Owner String (List String)
    | Input Int String Rank (Maybe String) a


type alias Splice a =
    { offset : Int, remove : Int, insert : List (Entry a) }


type alias Work =
    { facets : List String, owners : List String }


type alias Cache a =
    { revision : Int
    , tape : Tree (Entry a)
    , facets : Dict String (List a)
    , births : Dict String Int
    , idx : Index a
    }


empty : Cache a
empty =
    { revision = 0, tape = Ranked.empty, facets = Dict.empty, births = Dict.empty, idx = blank }


reject old =
    ( old, Work [] [] )


valid edits =
    let
        natural x =
            case x of
                Owner _ _ -> True
                Input occurrence _ _ _ _ -> occurrence >= 0
    in
    if List.all (\e -> e.offset >= 0 && e.remove >= 0 && List.all natural e.insert) edits then
        Just edits

    else
        Nothing


owners x =
    case x of
        Owner k cs -> cs ++ [ k ]
        Input _ _ _ _ _ -> []


unique xs =
    let
        add x ( seen, out ) =
            if Set.member x seen then
                ( seen, out )

            else
                ( Set.insert x seen, x :: out )
    in
    List.foldl add ( Set.empty, [] ) xs |> Tuple.second |> List.reverse


type alias Index a =
    { handles : Dict Int Int
    , counts : Dict String Int
    , buckets : Dict String (Dict Key (Entry a))
    , duplicates : Int
    }


blank : Index a
blank =
    Index Dict.empty Dict.empty Dict.empty 0


handle id add idx =
    let
        old = Maybe.withDefault 0 (Dict.get id idx.handles)
        n = old + (if add then 1 else -1)
        conflict count = if count > 1 then 1 else 0
    in
    { idx
        | handles = if n == 0 then Dict.remove id idx.handles else Dict.insert id n idx.handles
        , duplicates = idx.duplicates + conflict n - conflict old
    }


membership cs owner add idx =
    let
        adjust prior =
            let
                n = Maybe.withDefault 0 prior + (if add then 1 else -1)
            in
            if n == 0 then Nothing else Just n
    in
    { idx | counts = List.foldl (\k -> Dict.update k adjust) idx.counts (owner :: cs) }


bucket i token x add idx =
    let
        update prior =
            let
                rows = Maybe.withDefault Dict.empty prior
                next = if add then Dict.insert i x rows else Dict.remove i rows
            in
            if Dict.isEmpty next then Nothing else Just next
    in
    { idx | buckets = Dict.update token update idx.buckets }


-- Keep the prefix reversed while descending, so arbitrarily deep
-- insertions are tail recursive.
between left right =
    let
        above acc xs =
            case xs of
                [] -> List.reverse (1 :: acc)
                a :: rest ->
                    if a < limit then
                        List.reverse ((a + 1) :: acc)
                    else
                        above (a :: acc) rest

        go acc l r =
            case ( l, r ) of
                ( _, [] ) ->
                    above acc l

                ( [], b :: ys ) ->
                    if b == 0 then
                        go (0 :: acc) [] ys
                    else if b == 1 then
                        List.reverse (pivot :: 0 :: acc)
                    else
                        List.reverse ((b // 2) :: acc)

                ( a :: xs, b :: ys ) ->
                    if a == b then
                        go (a :: acc) xs ys
                    else
                        above (a :: acc) xs
    in
    go [] left right


begin old =
    { idx = old.idx, tape = old.tape, dirty = [] }


-- The dirty stream is accumulated in reverse and restored once at commit.
removeAt i remaining d =
    if remaining == 0 then
        d
    else
        case Ranked.at i d.tape of
            Nothing ->
                d

            Just ( key, x ) ->
                removeAt i (remaining - 1)
                    { idx = indexRow key x False False d.idx
                    , tape = Ranked.set key Nothing d.tape
                    , dirty = x :: d.dirty
                    }


apply d e =
    let
        i = min e.offset (Ranked.size d.tape)

        general () =
            let
                cut = removeAt i e.remove d

                bound j =
                    Ranked.at j cut.tape |> Maybe.map Tuple.first |> Maybe.withDefault []

                right = bound i

                insert x ( left, state ) =
                    let
                        key = between left right
                    in
                    ( key
                    , { idx = indexRow key x True False state.idx
                      , tape = Ranked.set key (Just x) state.tape
                      , dirty = x :: state.dirty
                      }
                    )
            in
            Tuple.second (List.foldl insert ( bound (i - 1), cut ) e.insert)
    in
    case ( e.remove, e.insert ) of
        ( 1, [ x ] ) ->
            case Ranked.at i d.tape of
                Just ( key, before ) ->
                    { idx = delta key before x d.idx
                    , tape = Ranked.set key (Just x) d.tape
                    , dirty = x :: before :: d.dirty
                    }

                Nothing -> general ()

        _ -> general ()


check draft =
    let
        token x =
            case x of
                Owner _ _ -> Nothing
                Input _ k _ _ _ -> Just k
    in
    if draft.idx.duplicates /= 0 then
        Nothing

    else
        Just ( draft, Work (unique (List.filterMap token (List.reverse draft.dirty))) (unique (List.concatMap owners (List.reverse draft.dirty))) )


refreshFacets old draft work =
    let
        add rank x (( vs, seen ) as acc) =
            case x of
                Owner _ _ ->
                    acc

                Input _ _ r key value ->
                    if r == rank && keep (Maybe.map (\k -> Set.member k seen) key) then
                        ( value :: vs, Maybe.withDefault seen (Maybe.map (\k -> Set.insert k seen) key) )

                    else
                        acc

        write k acc =
            case Dict.get k draft.idx.buckets of
                Nothing ->
                    Dict.remove k acc

                Just raw ->
                    let
                        rows = Dict.values raw
                        ( result, _ ) = List.foldl (\rank state -> List.foldl (add rank) state rows) ( [], Set.empty ) ranks
                    in
                    Dict.insert k (List.reverse result) acc
    in
    List.foldl write old.facets work.facets


refreshBirths old draft work =
    let
        update k =
            Dict.update k (\prior -> birth (Dict.member k draft.idx.counts) prior old.revision)
    in
    List.foldl update old.births work.owners


publish old draft work facets births =
    ( Cache (old.revision + 1) draft.tape facets births draft.idx, work )

indexRow i x add same idx =
    case x of
        Input id token _ _ _ -> if same then idx |> bucket i token x add else idx |> handle id add |> bucket i token x add
        Owner owner cs -> idx |> membership cs owner add

delta i before after idx =
    let
        same =
            case ( before, after ) of
                ( Input a _ _ _ _, Input b _ _ _ _ ) -> a == b
                _ -> False
    in
    idx |> indexRow i before False same |> indexRow i after True same

birth live prior revision =
    case ( live, prior ) of
        ( True, Just _ ) -> prior
        ( True, Nothing ) -> Just (revision + 1)
        ( False, Just _ ) -> Nothing
        ( False, Nothing ) -> Nothing

ranks = [Highest, High, Normal, Low, Lowest]

keep hit =
    case hit of
        Nothing -> True
        Just True -> False
        Just False -> True

limit = 32767
pivot = 16384

execute : Cache a -> Maybe (List (Splice a)) -> ( Cache a, Work )
execute old batch =
    case Maybe.andThen valid batch of
        Nothing -> (reject old)
        Just [] -> ( { old | revision = old.revision + 1 }, Work [] [] )
        Just edits ->
            case check (List.foldl (\e d -> (apply d e)) (begin old) edits) of
                Nothing -> (reject old)
                Just ( xs, work ) -> (publish old xs work (refreshFacets old xs work) (refreshBirths old xs work))
