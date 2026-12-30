// A persistent AVL dictionary. Path copying shares both subtrees and
// key/value pairs, so a rotation never clones an application payload.
use std::{borrow::Borrow, rc::Rc};
type Link<K, V> = Option<Rc<Node<K, V>>>;
struct Node<K, V> {
    item: Rc<(K, V)>,
    left: Link<K, V>,
    right: Link<K, V>,
    height: usize,
    size: usize,
}
pub struct TreeMap<K, V>(Link<K, V>);
impl<K, V> Clone for TreeMap<K, V> {
    fn clone(&self) -> Self {
        Self(self.0.clone())
    }
}
impl<K, V> Default for TreeMap<K, V> {
    fn default() -> Self {
        Self(None)
    }
}
fn size<K, V>(x: &Link<K, V>) -> usize {
    x.as_ref().map_or(0, |n| n.size)
}
fn height<K, V>(x: &Link<K, V>) -> usize {
    x.as_ref().map_or(0, |n| n.height)
}
fn node<K, V>(item: &Rc<(K, V)>, left: Link<K, V>, right: Link<K, V>) -> Link<K, V> {
    Some(Rc::new(Node {
        item: item.clone(),
        size: 1 + size(&left) + size(&right),
        height: 1 + height(&left).max(height(&right)),
        left,
        right,
    }))
}
fn balance<K, V>(x: &Rc<(K, V)>, l: Link<K, V>, r: Link<K, V>) -> Link<K, V> {
    if height(&l) > height(&r) + 1 {
        let a = l.unwrap();
        if height(&a.right) > height(&a.left) {
            let m = a.right.as_ref().unwrap();
            return node(
                &m.item,
                node(&a.item, a.left.clone(), m.left.clone()),
                node(x, m.right.clone(), r),
            );
        }
        return node(&a.item, a.left.clone(), node(x, a.right.clone(), r));
    }
    if height(&r) > height(&l) + 1 {
        let a = r.unwrap();
        if height(&a.left) > height(&a.right) {
            let m = a.left.as_ref().unwrap();
            return node(
                &m.item,
                node(x, l, m.left.clone()),
                node(&a.item, m.right.clone(), a.right.clone()),
            );
        }
        return node(&a.item, node(x, l, a.left.clone()), a.right.clone());
    }
    node(x, l, r)
}
fn write<K: Ord, V>(root: &Link<K, V>, key: &K, value: Option<Rc<(K, V)>>) -> Link<K, V> {
    let Some(t) = root else {
        return value.and_then(|x| node(&x, None, None));
    };
    match key.cmp(&t.item.0) {
        std::cmp::Ordering::Less => balance(&t.item, write(&t.left, key, value), t.right.clone()),
        std::cmp::Ordering::Greater => {
            balance(&t.item, t.left.clone(), write(&t.right, key, value))
        }
        std::cmp::Ordering::Equal => {
            if let Some(x) = value {
                return node(&x, t.left.clone(), t.right.clone());
            }
            if t.left.is_none() {
                return t.right.clone();
            }
            let Some(mut first) = t.right.as_ref() else {
                return t.left.clone();
            };
            while let Some(next) = &first.left {
                first = next
            }
            balance(
                &first.item,
                t.left.clone(),
                write(&t.right, &first.item.0, None),
            )
        }
    }
}
impl<K: Ord + Clone, V> TreeMap<K, V> {
    pub fn len(&self) -> usize {
        size(&self.0)
    }
    pub fn at(&self, mut rank: usize) -> Option<(&K, &V)> {
        let mut node = self.0.as_ref()?;
        loop {
            let left = size(&node.left);
            match rank.cmp(&left) {
                std::cmp::Ordering::Equal => return Some((&node.item.0, &node.item.1)),
                std::cmp::Ordering::Less => node = node.left.as_ref()?,
                std::cmp::Ordering::Greater => {
                    rank -= left + 1;
                    node = node.right.as_ref()?
                }
            }
        }
    }
    pub fn get<Q: Ord + ?Sized>(&self, key: &Q) -> Option<&V>
    where
        K: Borrow<Q>,
    {
        let mut t = &self.0;
        while let Some(x) = t {
            match key.cmp(x.item.0.borrow()) {
                std::cmp::Ordering::Less => t = &x.left,
                std::cmp::Ordering::Greater => t = &x.right,
                std::cmp::Ordering::Equal => return Some(&x.item.1),
            }
        }
        None
    }
    pub fn set(&mut self, key: &K, value: Option<V>) {
        self.0 = write(&self.0, key, value.map(|v| Rc::new((key.clone(), v))))
    }
    pub fn is_empty(&self) -> bool {
        self.0.is_none()
    }
    pub fn values(&self) -> Vec<&V> {
        fn collect<'a, K, V>(t: &'a Link<K, V>, out: &mut Vec<&'a V>) {
            if let Some(x) = t {
                collect(&x.left, out);
                out.push(&x.item.1);
                collect(&x.right, out)
            }
        }
        let mut out = Vec::new();
        collect(&self.0, &mut out);
        out
    }
}
