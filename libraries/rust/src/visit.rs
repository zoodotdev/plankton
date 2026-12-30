// Generated from Plankton's Lean models.
impl Plan {
    fn factory(
        &mut self,
        item: &FactoryItem,
        path: ItemPath,
        selected: &mut HashMap<FactoryKey, FactoryItem>,
    ) -> Result<(), RegistryError> {
        let key = item.key();
        let back_edge = cycle(&self.active, &key, &path);
        let winner = selected.entry(key.clone()).or_insert_with(|| item.clone());
        if back_edge.is_none() && !Rc::ptr_eq(&winner.0, &item.0) {
            Ok(())
        } else {
            if back_edge.is_some() {
                Err(back_edge.expect("active key has a cycle path"))
            } else {
                if self.complete.contains(&key) {
                    Ok(())
                } else {
                    self.active.push((key.clone(), path.clone()));
                    for edge in &item.0.edges {
                        if self.complete.contains(&edge.item.key()) {
                            continue;
                        }
                        self.factory(
                            &edge.item,
                            path.at(PathStep::Dependency(edge.name.clone())),
                            selected,
                        )?;
                    }
                    self.active.pop();
                    self.complete.insert(key);
                    self.entries.push(PlannedItem {
                        path,
                        item: Planned::Factory(item.clone()),
                    });
                    Ok(())
                }
            }
        }
    }
}
