#[path = "avl.rs"]
mod avl;
type Key = Vec<u16>;
use avl::TreeMap;
use std::{collections::HashSet, rc::Rc};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Rank {
    Lowest,
    Low,
    Normal,
    High,
    Highest,
}
#[derive(Clone, Debug)]
pub enum Entry<T> {
    Owner(String, Vec<String>),
    Input {
        handle: usize,
        token: String,
        rank: Rank,
        key: Option<String>,
        value: T,
    },
}
pub struct Splice<T> {
    pub offset: usize,
    pub remove: usize,
    pub insert: Vec<Entry<T>>,
}
#[derive(Default, Clone)]
pub struct Work {
    pub facets: Vec<String>,
    pub owners: Vec<String>,
}
type Facets<T> = TreeMap<String, Rc<Vec<T>>>;
type Births = TreeMap<String, usize>;

#[derive(Clone)]
struct Index<T> {
    handles: TreeMap<usize, usize>,
    counts: TreeMap<String, usize>,
    buckets: TreeMap<String, TreeMap<Key, Entry<T>>>,
    duplicates: usize,
}
impl<T> Default for Index<T> {
    fn default() -> Self {
        Self {
            handles: TreeMap::default(),
            counts: TreeMap::default(),
            buckets: TreeMap::default(),
            duplicates: 0,
        }
    }
}
fn handle<T>(idx: &mut Index<T>, id: usize, add: bool) {
    let prior = idx.handles.get(&id).copied().unwrap_or(0);
    let next = if add { prior + 1 } else { prior - 1 };
    if prior == 1 && next == 2 {
        idx.duplicates += 1;
    }
    if prior == 2 && next == 1 {
        idx.duplicates -= 1;
    }
    idx.handles.set(&id, (next != 0).then_some(next))
}
fn membership<T>(idx: &mut Index<T>, cs: &[String], owner: &String, add: bool) {
    for k in cs.iter().chain([owner]) {
        let n = idx.counts.get(k).copied().unwrap_or(0);
        let next = if add { n + 1 } else { n - 1 };
        idx.counts.set(k, (next != 0).then_some(next));
    }
}
fn bucket<T: Clone>(idx: &mut Index<T>, i: &Key, token: &String, x: &Entry<T>, add: bool) {
    let mut rows = idx.buckets.get(token).cloned().unwrap_or_default();
    rows.set(i, add.then(|| x.clone()));
    idx.buckets.set(token, (!rows.is_empty()).then_some(rows))
}
#[derive(Clone)]
pub struct Cache<T> {
    idx: Index<T>,
    pub revision: usize,
    pub tape: TreeMap<Key, Entry<T>>,
    pub facets: Facets<T>,
    pub births: Births,
}
impl<T> Cache<T> {
    pub fn empty() -> Self {
        Self {
            idx: Index::default(),
            revision: 0,
            tape: TreeMap::default(),
            facets: TreeMap::default(),
            births: TreeMap::default(),
        }
    }
}
fn reject<T: Clone>(old: &Cache<T>) -> (Cache<T>, Work) {
    (old.clone(), Work::default())
}
// Skip the shared prefix, then allocate in the unbounded suffix.
fn between(left: &[u16], right: &[u16]) -> Key {
    let mut p = left.iter().zip(right).take_while(|(a, b)| a == b).count();
    if p == left.len() && p < right.len() {
        while right[p] == 0 {
            p += 1
        }
        let mut key = right[..p].to_vec();
        if right[p] == 1 {
            key.extend([0, PIVOT]);
        } else {
            key.push(right[p] / 2)
        }
        return key;
    }
    if p < right.len() {
        p += 1;
    }
    while left.get(p) == Some(&LIMIT) {
        p += 1
    }
    let mut key = left[..p].to_vec();
    key.push(left.get(p).copied().unwrap_or(0) + 1);
    key
}

struct Draft<T> {
    idx: Index<T>,
    tape: TreeMap<Key, Entry<T>>,
    dirty: Vec<Entry<T>>,
}
fn begin<T: Clone>(old: &Cache<T>) -> Draft<T> {
    Draft {
        idx: old.idx.clone(),
        tape: old.tape.clone(),
        dirty: vec![],
    }
}
fn apply<T: Clone>(mut d: Draft<T>, e: &Splice<T>) -> Draft<T> {
    let i = e.offset.min(d.tape.len());
    if e.remove == 1 && e.insert.len() == 1 {
        if let Some((key, before)) = d.tape.at(i) {
            let key = key.clone();
            delta(&mut d.idx, &key, before, &e.insert[0]);
            d.dirty.push(before.clone());
            d.dirty.push(e.insert[0].clone());
            d.tape.set(&key, Some(e.insert[0].clone()));
            return d;
        }
    }
    for _ in 0..e.remove {
        let Some((key, x)) = d.tape.at(i) else { break };
        index_row(&mut d.idx, key, x, false, false);
        d.dirty.push(x.clone());
        let key = key.clone();
        d.tape.set(&key, None);
    }
    if !e.insert.is_empty() {
        let mut left = i
            .checked_sub(1)
            .and_then(|j| d.tape.at(j))
            .map(|(k, _)| k.clone())
            .unwrap_or_default();
        let right = d.tape.at(i).map(|(k, _)| k.clone()).unwrap_or_default();
        for x in &e.insert {
            left = between(&left, &right);
            index_row(&mut d.idx, &left, x, true, false);
            d.tape.set(&left, Some(x.clone()));
            d.dirty.push(x.clone());
        }
    }
    d
}
fn check<T>(mut draft: Draft<T>) -> Option<(Draft<T>, Work)> {
    if draft.idx.duplicates != 0 {
        return None;
    }
    let dirty = std::mem::take(&mut draft.dirty);
    let mut w = Work::default();
    let mut owners = HashSet::new();
    let mut facets = HashSet::new();
    for x in dirty {
        match x {
            Entry::Owner(k, cs) => {
                for key in cs.into_iter().chain([k]) {
                    if owners.insert(key.clone()) {
                        w.owners.push(key)
                    }
                }
            }
            Entry::Input { token, .. } => {
                if facets.insert(token.clone()) {
                    w.facets.push(token)
                }
            }
        }
    }
    Some((draft, w))
}
fn refresh_facets<T: Clone>(old: &Cache<T>, draft: &Draft<T>, w: &Work) -> Facets<T> {
    let mut result = old.facets.clone();
    for k in &w.facets {
        let mut out = Vec::new();
        if let Some(bucket) = draft.idx.buckets.get(k) {
            let rows = bucket.values();
            let mut seen = HashSet::new();
            for r in RANKS {
                for x in &rows {
                    if let Entry::Input {
                        rank, key, value, ..
                    } = x
                    {
                        if rank == r && keep(key.as_ref().map(|v| !seen.insert(v))) {
                            out.push(value.clone())
                        }
                    }
                }
            }
        }
        result.set(k, (!out.is_empty()).then(|| Rc::new(out)))
    }
    result
}
fn refresh_births<T>(old: &Cache<T>, draft: &Draft<T>, w: &Work) -> Births {
    let mut result = old.births.clone();
    for k in &w.owners {
        result.set(
            k,
            birth(
                draft.idx.counts.get(k).is_some(),
                old.births.get(k).copied(),
                old.revision,
            ),
        );
    }
    result
}
fn publish<T: Clone>(
    old: &Cache<T>,
    draft: &Draft<T>,
    w: &Work,
    facets: Facets<T>,
    births: Births,
) -> (Cache<T>, Work) {
    (
        Cache {
            revision: old.revision + 1,
            idx: draft.idx.clone(),
            tape: draft.tape.clone(),
            facets,
            births,
        },
        w.clone(),
    )
}

fn index_row<T: Clone>(idx: &mut Index<T>, i: &Key, x: &Entry<T>, add: bool, same: bool) {
    match x {
        Entry::Input {
            handle: id, token, ..
        } => {
            if same {
                bucket(idx, i, token, x, add);
            } else {
                handle(idx, *id, add);
                bucket(idx, i, token, x, add);
            }
        }
        Entry::Owner(owner, cs) => {
            membership(idx, cs, owner, add);
        }
    }
}
fn delta<T: Clone>(idx: &mut Index<T>, i: &Key, before: &Entry<T>, after: &Entry<T>) {
    let same =
        matches!((before,after),(Entry::Input{handle:a,..},Entry::Input{handle:b,..}) if a==b);
    index_row(idx, i, before, false, same);
    index_row(idx, i, after, true, same);
}

fn birth(live: bool, prior: Option<usize>, revision: usize) -> Option<usize> {
    match (live, prior.is_some()) {
        (true, true) => prior,
        (true, false) => Some(revision + 1),
        (false, true) => None,
        (false, false) => None,
    }
}
const RANKS: &[Rank] = &[
    Rank::Highest,
    Rank::High,
    Rank::Normal,
    Rank::Low,
    Rank::Lowest,
];
fn keep(hit: Option<bool>) -> bool {
    match hit {
        None => true,
        Some(true) => false,
        Some(false) => true,
    }
}
const LIMIT: u16 = 32767;
const PIVOT: u16 = 16384;
pub fn execute<T: Clone>(old: &Cache<T>, batch: Result<&[Splice<T>], &str>) -> (Cache<T>, Work) {
    match batch {
        Err(_) => reject(old),
        Ok([]) => (
            Cache {
                revision: old.revision + 1,
                ..old.clone()
            },
            Work::default(),
        ),
        Ok(edits) => match check(edits.iter().fold(begin(old), |d, e| apply(d, e))) {
            None => reject(old),
            Some((ref xs, ref work)) => publish(
                old,
                xs,
                work,
                refresh_facets(old, xs, work),
                refresh_births(old, xs, work),
            ),
        },
    }
}
