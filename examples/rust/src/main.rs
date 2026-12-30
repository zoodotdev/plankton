use plankton::{Binding, BindingOptions, Facet, Precedence, Registry, RegistryError};

struct Notices;

impl Facet for Notices {
    type Input = &'static str;
    type Output = Vec<Self::Input>;

    fn combine(values: Self::Output) -> Self::Output {
        values
    }
}

fn notice(message: &'static str, precedence: Precedence) -> Binding {
    Binding::with_options::<Notices>(
        move || message,
        BindingOptions {
            key: Some("marquee".into()),
            precedence,
        },
    )
}

fn main() -> Result<(), RegistryError> {
    futures_lite::future::block_on(async {
        let mut app = Registry::new();
        for solar_surplus in [false, true, false] {
            let mut extensions =
                vec![notice("Seed swap in the courtyard", Precedence::Default).into()];
            if solar_surplus {
                extensions.push(
                    notice("Surplus solar! Charge your bike for free", Precedence::High).into(),
                );
            }
            app.configure(extensions).await?;
            println!("{}", app.get::<Notices>().join(", "));
        }
        app.dispose().await
    })
}
