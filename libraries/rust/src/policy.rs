// Generated from Plankton's Lean models.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord)]
pub enum Precedence {
    Highest,
    High,
    #[default]
    Default,
    Low,
    Lowest,
}
fn accept_key(seen: &mut HashSet<String>, key: Option<&String>) -> bool {
    match key {
        None => true,
        Some(k) if seen.insert(k.clone()) => true,
        Some(_) => false,
    }
}
impl<T: ?Sized> Resolution<T> {
    pub(crate) fn from_providers(mut providers: Vec<(Origin, Rc<T>)>) -> Self {
        match providers.len() {
            0 => Self::Missing,
            1 => Self::Ready(ServiceHandle::new(providers.swap_remove(0).1)),
            _ => Self::Conflict(providers.into_iter().map(|(origin, _)| origin).collect()),
        }
    }
}
