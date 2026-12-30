// Generated from Plankton's Lean models.
fn readable(acquiring: bool) -> bool {
    if acquiring { false } else { true }
}
fn select_owner(
    current: Option<&Mounted>,
    changed: impl FnOnce(&Mounted) -> bool,
) -> Result<Option<&Mounted>, RegistryError> {
    match current {
        None => Ok(None),
        Some(owner) => {
            if changed(owner) {
                Err(RegistryError::RetainedFactoryChanged(
                    owner.instance.origin.clone(),
                ))
            } else {
                Ok(Some(owner))
            }
        }
    }
}
fn apply_replacement(
    mounted: &mut Mounted,
    key: &FactoryKey,
    replacement: Option<&(FactoryKey, Vec<Extension>)>,
) {
    if let Some((owner, children)) = replacement
        && owner == key
    {
        mounted.children.clone_from(children);
    }
}
fn cleanup_order(
    stop: Option<Cleanup>,
    dispose: Option<Cleanup>,
) -> [(HookPhase, Option<Cleanup>); 2] {
    [(HookPhase::Stop, stop), (HookPhase::Dispose, dispose)]
}
impl Draft {
    fn disposal_order(&self) -> Result<Vec<FactoryKey>, RegistryError> {
        // Captures precede their consumers. Only a child already in the
        // registration prefix can invalidate the reverse traversal.
        let mut seen = HashSet::new();
        let mut children = Vec::new();
        let mut repair = HashSet::new();
        for key in &self.order {
            seen.insert(key);
            self.add_children(&self.mounted[key].children, &mut children);
            for child in children.drain(..) {
                if seen.contains(&child) {
                    repair.insert(child);
                }
            }
        }
        if repair.is_empty() {
            return Ok(self.order.iter().rev().cloned().collect());
        }
        // Marks propagate to consumers and owned children in registration order.
        let mut before = HashMap::<FactoryKey, Vec<FactoryKey>>::new();
        for key in &self.order {
            let mounted = &self.mounted[key];
            for dependency in &mounted.instance.dependencies {
                let dep = dependency.definition.key();
                if repair.contains(&dep) {
                    repair.insert(key.clone());
                    before.entry(dep).or_default().push(key.clone());
                }
            }
            self.add_children(&mounted.children, &mut children);
            for child in children.drain(..) {
                if repair.contains(key) || repair.contains(&child) {
                    repair.insert(child.clone());
                    before.entry(key.clone()).or_default().push(child);
                }
            }
        }
        let mut order = ReleaseOrder {
            draft: self,
            before,
            active: Vec::new(),
            complete: HashSet::new(),
            result: Vec::new(),
        };
        for key in self.order.iter().rev() {
            if repair.contains(key) || order.before.contains_key(key) {
                order.visit(key)?;
            } else {
                order.result.push(key.clone());
            }
        }
        Ok(order.result)
    }
}
impl Registry {
    fn settle_draft(
        &mut self,
        roots: Vec<Extension>,
        draft: Draft,
        result: Result<(Vec<FactoryKey>, Snapshot), RegistryError>,
    ) -> Settlement {
        let (disposal, snapshot) = match result {
            Ok(pair) => pair,
            Err(cause) => {
                let acquired = draft
                    .disposal_order()
                    // A rejected lifetime cycle cannot satisfy all child edges.
                    // Dependencies were acquired first, so unwind in reverse instead.
                    .unwrap_or_else(|_| draft.order.iter().rev().cloned().collect())
                    .into_iter()
                    .filter(|key| !self.mounted.contains_key(key))
                    .map(|key| draft.mounted[&key].instance.clone())
                    .collect();
                return Settlement::Rollback { cause, acquired };
            }
        };
        let removed = self
            .disposal
            .iter()
            .filter(|&key| !draft.mounted.contains_key(key))
            .map(|key| self.mounted[key].instance.clone())
            .collect();
        let added = draft
            .order
            .iter()
            .filter(|&key| !self.mounted.contains_key(key))
            .map(|key| draft.mounted[key].instance.clone())
            .collect();
        self.roots = roots;
        self.disposal = disposal;
        self.mounted = draft.mounted;
        self.published.publish(snapshot);
        Settlement::Commit { removed, added }
    }
}
impl Settlement {
    async fn finish(self) -> Result<(), RegistryError> {
        let mut failures = Vec::new();
        match self {
            Self::Commit { removed, added } => {
                for instance in removed {
                    instance.release(&mut failures).await;
                }
                for instance in added {
                    instance.start(&mut failures);
                }
                if failures.is_empty() {
                    Ok(())
                } else {
                    Err(RegistryError::Settling(failures))
                }
            }
            Self::Rollback { cause, acquired } => {
                for instance in acquired {
                    instance.release(&mut failures).await;
                }
                if failures.is_empty() {
                    Err(cause)
                } else {
                    Err(RegistryError::Rollback {
                        cause: Box::new(cause),
                        failures,
                    })
                }
            }
        }
    }
}
