# The demo data of the brewery: the users (one of each role, the password
# "brewery-demo"), and a brewery with its recipes, its stock, its tanks, its
# batches around today, its quality tests, its customers and shipments, and
# the board of the cellar.
#
#     mix run priv/repo/seeds.exs
#
# The records go through the actions of the resources, with an admin as the
# actor (the policies apply). The data is the same on each run (a fixed seed).

alias Brewery.Production.{
  Batch,
  CellarStage,
  CellarTask,
  Customer,
  Ingredient,
  IngredientCategory,
  QualityTest,
  Recipe,
  RecipeIngredient,
  Shipment,
  Staff,
  Supplier,
  Tank
}

:rand.seed(:exsss, {2026, 11, 22})

require Ash.Query

# The demo admin is there: the brewery has its data. (Not "any user": the
# browser tests run the seeds in a sandbox of a database that other tests
# may have left a user in.)
if Brewery.Accounts.User
   |> Ash.Query.filter(email == "admin@brewery.test")
   |> Ash.exists?(authorize?: false) do
  IO.puts("The brewery has data already: nothing to do.")
  System.halt(0)
end

pick = fn list -> Enum.at(list, :rand.uniform(length(list)) - 1) end
today = Date.utc_today()
days = fn n -> Date.add(today, n) end

# The users ---------------------------------------------------------------------

users =
  for {email, name, role} <- [
        {"admin@brewery.test", "Alex Admin", :admin},
        {"manager@brewery.test", "Morgan Reyes", :manager},
        {"brewer@brewery.test", "Ana Brewer", :brewer},
        {"quality@brewery.test", "Quinn Okafor", :quality},
        {"sales@brewery.test", "Sam Lindqvist", :sales},
        {"viewer@brewery.test", "Vic Viewer", :viewer}
      ] do
    Ash.Seed.seed!(Brewery.Accounts.User, %{
      email: email,
      name: name,
      role: role,
      hashed_password: Bcrypt.hash_pwd_salt("brewery-demo")
    })
  end

admin = hd(users)
opts = [actor: admin]
create = fn resource, input -> Ash.create!(resource, input, opts) end

# The staff, the suppliers, and the stock ----------------------------------------

staff =
  for {name, role, hired} <- [
        {"Ana Brewer", :brewer, -1400},
        {"Ben Kowalski", :brewer, -900},
        {"Chloé Martin", :cellar, -700},
        {"Dev Patel", :cellar, -320},
        {"Quinn Okafor", :quality, -1100},
        {"Sam Lindqvist", :sales, -500},
        {"Morgan Reyes", :manager, -2000},
        {"Elif Demir", :brewer, -60}
      ] do
    create.(Staff, %{
      name: name,
      role: role,
      # The member's account, which gets the notifications of their batches.
      # (`User.name` is a `:ci_string`.)
      user_id: Enum.find_value(users, &(to_string(&1.name) == name && &1.id)),
      email:
        name
        |> String.downcase()
        |> String.replace(~r/[^a-z]+/, ".")
        |> Kernel.<>("@brewery.test"),
      phone: "+1 555 01#{:rand.uniform(89) + 10}",
      hired_on: days.(hired),
      bio:
        "#{name} joined as a #{role}. Favorite beer: #{pick.(["a crisp pilsner", "a hazy IPA", "an oatmeal stout", "a dry saison"])}."
    })
  end

brewers = Enum.filter(staff, &(&1.role == :brewer))
testers = Enum.filter(staff, &(&1.role in [:quality, :cellar]))

suppliers =
  for {name, code, country, rating} <- [
        {"Malt Masters", "MALT", "Germany", 5},
        {"Hop Valley Farms", "HOPV", "USA", 4},
        {"Yeast Lab Co.", "YLAB", "Belgium", 5},
        {"Northern Grain", "NGRN", "Canada", 3},
        {"Pacific Hops", "PHOP", "New Zealand", 4},
        {"Adjunct & Co.", "ADJ", "USA", 2}
      ] do
    create.(Supplier, %{
      name: name,
      code: code,
      country: country,
      rating: rating,
      contact_email: "orders@#{code |> String.downcase()}.example",
      phone: "+1 555 02#{:rand.uniform(89) + 10}"
    })
  end

[malt_sup, hop_sup, yeast_sup, grain_sup, pac_sup, adj_sup] = suppliers

category = fn name, parent ->
  create.(IngredientCategory, %{name: name, parent_id: parent && parent.id})
end

malts = category.("Malts", nil)
base_malts = category.("Base malts", malts)
specialty = category.("Specialty malts", malts)
roasted = category.("Roasted", specialty)
hops = category.("Hops", nil)
bittering = category.("Bittering", hops)
aroma = category.("Aroma", hops)
yeasts = category.("Yeasts", nil)
ale_yeast = category.("Ale", yeasts)
lager_yeast = category.("Lager", yeasts)
adjuncts = category.("Adjuncts", nil)

ingredients =
  for {name, kind, cat, sup, stock, reorder, cost, alpha} <- [
        {"Pilsner malt", :malt, base_malts, malt_sup, 820, 400, "1.10", nil},
        {"Pale ale malt", :malt, base_malts, grain_sup, 640, 400, "1.05", nil},
        {"Maris Otter", :malt, base_malts, malt_sup, 180, 250, "1.60", nil},
        {"Munich malt", :malt, specialty, malt_sup, 210, 100, "1.35", nil},
        {"Crystal 60", :malt, specialty, grain_sup, 45, 60, "1.80", nil},
        {"Chocolate malt", :malt, roasted, malt_sup, 38, 25, "2.20", nil},
        {"Roasted barley", :malt, roasted, grain_sup, 22, 25, "2.10", nil},
        {"Flaked oats", :adjunct, adjuncts, adj_sup, 90, 50, "1.40", nil},
        {"Citra", :hop, aroma, hop_sup, 36, 20, "28.00", "12.5"},
        {"Mosaic", :hop, aroma, hop_sup, 14, 20, "30.00", "11.8"},
        {"Nelson Sauvin", :hop, aroma, pac_sup, 9, 10, "34.00", "12.0"},
        {"Magnum", :hop, bittering, hop_sup, 25, 10, "18.00", "14.0"},
        {"Saaz", :hop, aroma, malt_sup, 18, 10, "22.00", "3.5"},
        {"US-05 ale yeast", :yeast, ale_yeast, yeast_sup, 40, 20, "95.00", nil},
        {"Belgian saison yeast", :yeast, ale_yeast, yeast_sup, 6, 10, "110.00", nil},
        {"W-34/70 lager yeast", :yeast, lager_yeast, yeast_sup, 22, 10, "105.00", nil},
        {"Lactose", :adjunct, adjuncts, adj_sup, 15, 20, "3.20", nil},
        {"Gypsum", :water_agent, adjuncts, adj_sup, 12, 5, "4.00", nil}
      ] do
    create.(Ingredient, %{
      name: name,
      kind: kind,
      category_id: cat.id,
      supplier_id: sup.id,
      stock_kg: Decimal.new(stock),
      reorder_level_kg: Decimal.new(reorder),
      cost_per_kg: Decimal.new(cost),
      alpha_acid: alpha && Decimal.new(alpha),
      lot_number: "L#{:rand.uniform(8999) + 1000}",
      origin: sup.country
    })
  end

ingredient = fn name -> Enum.find(ingredients, &(&1.name == name)) end

# The recipes ---------------------------------------------------------------------

recipes =
  for {name, style, abv, og, fg, ibu, srm, status, lines} <- [
        {"Hazy Daze", :hazy_ipa, "6.8", "1.064", "1.012", 45, 5, :active,
         [
           {"Pale ale malt", 180, :mash},
           {"Flaked oats", 30, :mash},
           {"Citra", 3, :whirlpool},
           {"Mosaic", 4, :dry_hop},
           {"US-05 ale yeast", 1, :fermentation}
         ]},
        {"Night Shift", :stout, "7.2", "1.072", "1.018", 40, 40, :active,
         [
           {"Maris Otter", 160, :mash},
           {"Chocolate malt", 15, :mash},
           {"Roasted barley", 12, :mash},
           {"Magnum", 2, :boil},
           {"US-05 ale yeast", 1, :fermentation}
         ]},
        {"Crisp Morning", :pilsner, "4.9", "1.048", "1.010", 32, 3, :active,
         [
           {"Pilsner malt", 200, :mash},
           {"Saaz", 4, :boil},
           {"W-34/70 lager yeast", 1, :fermentation}
         ]},
        {"Farmhouse Lane", :saison, "6.2", "1.056", "1.004", 28, 6, :active,
         [
           {"Pilsner malt", 150, :mash},
           {"Munich malt", 25, :mash},
           {"Saaz", 3, :boil},
           {"Belgian saison yeast", 1, :fermentation}
         ]},
        {"Copper Kettle", :pale_ale, "5.4", "1.052", "1.011", 38, 10, :active,
         [
           {"Pale ale malt", 170, :mash},
           {"Crystal 60", 12, :mash},
           {"Magnum", 1, :boil},
           {"Citra", 2, :whirlpool}
         ]},
        {"Velvet Porter", :porter, "5.8", "1.058", "1.016", 30, 32, :draft,
         [{"Maris Otter", 150, :mash}, {"Chocolate malt", 12, :mash}, {"Lactose", 8, :boil}]},
        {"Southern Cross", :ipa, "6.5", "1.062", "1.011", 60, 7, :draft,
         [{"Pale ale malt", 175, :mash}, {"Nelson Sauvin", 5, :dry_hop}, {"Magnum", 2, :boil}]},
        {"Old Faithful", :lager, "5.0", "1.050", "1.011", 22, 4, :retired,
         [
           {"Pilsner malt", 190, :mash},
           {"Munich malt", 15, :mash},
           {"W-34/70 lager yeast", 1, :fermentation}
         ]}
      ] do
    recipe =
      create.(Recipe, %{
        name: name,
        style: style,
        target_abv: Decimal.new(abv),
        target_og: Decimal.new(og),
        target_fg: Decimal.new(fg),
        ibu: ibu,
        srm: srm,
        batch_size_l: Decimal.new(1000),
        description: "#{name} is our #{style |> to_string() |> String.replace("_", " ")}.",
        tasting_notes:
          pick.([
            "Bright citrus and soft bitterness.",
            "Coffee, cocoa, and a dry finish.",
            "Crisp, clean, and floral.",
            "Peppery and fruity, very dry."
          ])
      })

    for {ingredient_name, quantity, addition} <- lines do
      create.(RecipeIngredient, %{
        recipe_id: recipe.id,
        ingredient_id: ingredient.(ingredient_name).id,
        quantity: Decimal.new(quantity),
        unit: :kg,
        addition: addition,
        minute: if(addition == :boil, do: 60, else: nil)
      })
    end

    recipe =
      if status in [:active, :retired],
        do: Ash.update!(recipe, %{}, Keyword.put(opts, :action, :activate)),
        else: recipe

    if status == :retired,
      do: Ash.update!(recipe, %{}, Keyword.put(opts, :action, :retire)),
      else: recipe
  end

active_recipes = Enum.filter(recipes, &(&1.status == :active))

# The tanks and the batches -------------------------------------------------------

tanks =
  for {name, kind, capacity, status} <- [
        {"FV-1", :fermenter, 2000, :in_use},
        {"FV-2", :fermenter, 2000, :in_use},
        {"FV-3", :fermenter, 2000, :in_use},
        {"FV-4", :fermenter, 1000, :cleaning},
        {"BT-1", :brite, 2000, :in_use},
        {"BT-2", :brite, 2000, :available},
        {"MT-1", :mash_tun, 1500, :available},
        {"KT-1", :kettle, 1500, :maintenance}
      ] do
    create.(Tank, %{
      name: name,
      kind: kind,
      capacity_l: Decimal.new(capacity),
      status: status,
      location: "Cellar",
      last_cleaned_on: days.(-:rand.uniform(30))
    })
  end

fermenters = Enum.filter(tanks, &(&1.kind in [:fermenter, :brite]))

stage_of = fn brew_offset ->
  cond do
    brew_offset > 0 -> :planned
    brew_offset > -2 -> :brewing
    brew_offset > -14 -> :fermenting
    brew_offset > -24 -> :conditioning
    brew_offset > -28 -> :packaging
    true -> :complete
  end
end

batches =
  for n <- 1..40 do
    offset = 45 - n * 3 + :rand.uniform(3)
    stage = stage_of.(offset)
    recipe = pick.(active_recipes)
    og = Decimal.add(recipe.target_og, Decimal.new("0.00#{:rand.uniform(3)}"))
    fg = Decimal.add(recipe.target_fg, Decimal.new("0.00#{:rand.uniform(2)}"))
    measured? = stage not in [:planned, :brewing]

    create.(Batch, %{
      batch_number: "B-2026-#{String.pad_leading(to_string(n), 3, "0")}",
      recipe_id: recipe.id,
      brewer_id: pick.(brewers).id,
      tank_id: pick.(fermenters).id,
      stage: if(n == 7, do: :dumped, else: stage),
      brew_date: days.(offset),
      package_date: days.(offset + 26 - if(rem(n, 9) == 0, do: 8, else: 0)),
      volume: Decimal.new(900 + :rand.uniform(100)),
      notes: if(rem(n, 5) == 0, do: "Dry hop at day 4. Taste before transfer.")
    })
    |> then(fn batch ->
      if measured?,
        do:
          Ash.update!(
            batch,
            %{
              actual_og: og,
              actual_fg: if(stage in [:conditioning, :packaging, :complete], do: fg)
            },
            opts
          ),
        else: batch
    end)
  end

# A measure of its kind, from a step of 1 to 5.
quality_value = fn kind, step ->
  case kind do
    :gravity -> Decimal.add(Decimal.new("1.006"), Decimal.mult(Decimal.new("0.002"), step))
    :ph -> Decimal.add(Decimal.new("4.0"), Decimal.mult(Decimal.new("0.1"), step))
    :abv -> Decimal.add(Decimal.new("4.5"), Decimal.mult(Decimal.new("0.5"), step))
    :sensory -> Decimal.new(5 + step)
    :micro -> Decimal.new((step - 1) * 5)
  end
end

for batch <- batches, batch.stage not in [:planned, :brewing], i <- 1..:rand.uniform(3) do
  kind = pick.([:gravity, :ph, :abv, :sensory, :micro])

  create.(QualityTest, %{
    batch_id: batch.id,
    kind: kind,
    tested_at: DateTime.new!(Date.add(batch.brew_date, i * 3), ~T[10:30:00]),
    value: quality_value.(kind, :rand.uniform(5)),
    unit: %{gravity: "SG", ph: "pH", abv: "%", sensory: "pts", micro: "cfu"}[kind],
    passed: :rand.uniform(10) > 1,
    tester_id: pick.(testers).id,
    notes: if(:rand.uniform(4) == 1, do: "Slight haze; retest in two days.")
  })
end

# The customers and the shipments --------------------------------------------------

customers =
  for {name, kind, city, country} <- [
        {"The Hop Garden", :taproom, "Portland", "USA"},
        {"Riverside Bistro", :restaurant, "Seattle", "USA"},
        {"Northwind Distributors", :distributor, "Vancouver", "Canada"},
        {"Corner Bottle Shop", :retailer, "Boise", "USA"},
        {"Salt & Malt", :restaurant, "Portland", "USA"},
        {"Highline Taps", :taproom, "Denver", "USA"},
        {"Coastal Beverage", :distributor, "San Diego", "USA"}
      ] do
    create.(Customer, %{
      name: name,
      kind: kind,
      city: city,
      country: country,
      email: "buyer@#{name |> String.downcase() |> String.replace(~r/[^a-z]+/, "")}.example",
      credit_limit: Decimal.new(5000 + :rand.uniform(20) * 1000)
    })
  end

packaged = Enum.filter(batches, &(&1.stage in [:packaging, :complete]))

for n <- 1..14 do
  ship = days.(-20 + n * 3)

  lines =
    for batch <- Enum.take_random(packaged, :rand.uniform(2)),
        do: %{
          "batch_id" => batch.id,
          "description" => batch.batch_number,
          "kegs" => :rand.uniform(10),
          "cases" => :rand.uniform(40)
        }

  shipment =
    create.(Shipment, %{
      number: "S-2026-#{String.pad_leading(to_string(n), 3, "0")}",
      customer_id: pick.(customers).id,
      ship_date: ship,
      delivery_date: Date.add(ship, :rand.uniform(4)),
      carrier: pick.([:truck, :truck, :courier, :pickup]),
      lines: lines
    })

  steps =
    cond do
      n < 6 -> [:submit, :approve, :ship, :deliver]
      n < 9 -> [:submit, :approve, :ship]
      n < 11 -> [:submit, :approve]
      n < 13 -> [:submit]
      n == 13 -> [:submit, :reject]
      true -> []
    end

  Enum.reduce(steps, shipment, fn step, shipment ->
    Ash.update!(shipment, %{}, Keyword.put(opts, :action, step))
  end)
end

# The cellar board -------------------------------------------------------------------

stages =
  for {name, decoration, limit} <- [
        {"To do", nil, nil},
        {"Doing", :info, 3},
        {"Waiting", :warning, 2},
        {"Done", :success, nil}
      ],
      do: create.(CellarStage, %{name: name, decoration: decoration, wip_limit: limit})

# The hours of a task are the wall time of the brewery (Berlin), kept in UTC.
at = fn day, time ->
  day
  |> DateTime.new!(time, "Europe/Berlin", Tz.TimeZoneDatabase)
  |> DateTime.shift_zone!("Etc/UTC", Tz.TimeZoneDatabase)
end

for {title, stage, priority, due, hours} <- [
      {"Dry hop FV-2 with Mosaic", 0, :high, 1, {~T[10:00:00], ~T[10:45:00]}},
      {"Transfer B-2026-031 to BT-1", 1, :urgent, 0, {~T[15:30:00], ~T[17:00:00]}},
      {"Clean and sanitize FV-4", 1, :normal, 0, {~T[07:00:00], ~T[08:30:00]}},
      {"Replace the gasket of KT-1", 2, :high, -2, nil},
      {"Order more saison yeast", 0, :normal, 3, nil},
      {"Calibrate the pH meter", 0, :low, 7, {~T[08:00:00], ~T[08:30:00]}},
      {"Carbonate BT-1", 2, :normal, 1, {~T[13:00:00], ~T[14:30:00]}},
      {"Keg B-2026-028", 3, :normal, -1, {~T[08:00:00], ~T[12:00:00]}},
      {"Inventory of the hops", 3, :low, -5, nil}
    ] do
  {starts, ends} = if hours, do: hours, else: {nil, nil}

  create.(CellarTask, %{
    title: title,
    stage_id: Enum.at(stages, stage).id,
    priority: priority,
    due_on: days.(due),
    starts_at: starts && at.(days.(due), starts),
    ends_at: ends && at.(days.(due), ends),
    assignee_id: pick.(staff).id,
    tank_id: pick.(tanks).id,
    description: "From the morning meeting."
  })
end

# The brew day of the next batch, hour by hour: the brewer mashes in at
# nine, and the wort is in its fermenter in the afternoon.
next_brew =
  batches
  |> Enum.filter(&(Date.compare(&1.brew_date, today) != :lt))
  |> Enum.min_by(& &1.brew_date)

mash_tun = Enum.find(tanks, &(&1.kind == :mash_tun))
kettle = Enum.find(tanks, &(&1.kind == :kettle))
brewer = Enum.find(staff, &(&1.id == next_brew.brewer_id))

for {title, tank, starts, ends} <- [
      {"Mill the malt", mash_tun, ~T[08:15:00], ~T[09:00:00]},
      {"Mash in", mash_tun, ~T[09:00:00], ~T[11:15:00]},
      {"Lauter and sparge", mash_tun, ~T[11:15:00], ~T[12:30:00]},
      {"Boil and hop", kettle, ~T[12:30:00], ~T[13:45:00]},
      {"Whirlpool", kettle, ~T[13:45:00], ~T[14:15:00]},
      {"Transfer to the fermenter", nil, ~T[14:15:00], ~T[15:00:00]},
      {"Clean the brewhouse", kettle, ~T[15:00:00], ~T[16:00:00]}
    ] do
  create.(CellarTask, %{
    title: "#{title} (#{next_brew.batch_number})",
    stage_id: hd(stages).id,
    priority: :normal,
    due_on: next_brew.brew_date,
    starts_at: at.(next_brew.brew_date, starts),
    ends_at: at.(next_brew.brew_date, ends),
    assignee_id: (brewer || pick.(staff)).id,
    tank_id: if(tank, do: tank.id, else: next_brew.tank_id),
    description: "The brew day of #{next_brew.batch_number}."
  })
end

# The history of the half year before, for the charts of Reports: complete
# batches (numbered B-1001 on, after the batches of the year in a list that
# sorts by number), the pH and the gravity of each, and delivered
# shipments.

history =
  for n <- 1..36 do
    offset = -80 - n * 3 - :rand.uniform(2)

    create.(Batch, %{
      batch_number: "B-#{1000 + n}",
      recipe_id: pick.(active_recipes).id,
      brewer_id: pick.(brewers).id,
      tank_id: pick.(fermenters).id,
      stage: :complete,
      brew_date: days.(offset),
      package_date: days.(offset + 26),
      volume: Decimal.new(850 + :rand.uniform(150))
    })
  end

for batch <- history, {kind, day} <- [ph: 4, gravity: 7, ph: 12] do
  create.(QualityTest, %{
    batch_id: batch.id,
    kind: kind,
    tested_at: DateTime.new!(Date.add(batch.brew_date, day), ~T[09:00:00]),
    value: quality_value.(kind, :rand.uniform(5)),
    unit: %{gravity: "SG", ph: "pH"}[kind],
    passed: :rand.uniform(12) > 1,
    tester_id: pick.(testers).id
  })
end

for n <- 1..30 do
  ship = days.(-185 + n * 5 + :rand.uniform(3))

  lines =
    for batch <- Enum.take_random(history, :rand.uniform(2)),
        do: %{
          "batch_id" => batch.id,
          "description" => batch.batch_number,
          "kegs" => :rand.uniform(12),
          "cases" => :rand.uniform(50)
        }

  shipment =
    create.(Shipment, %{
      number: "S-#{1000 + n}",
      customer_id: pick.(customers).id,
      ship_date: ship,
      delivery_date: Date.add(ship, :rand.uniform(4)),
      carrier: pick.([:truck, :truck, :courier, :pickup]),
      lines: lines
    })

  Enum.reduce([:submit, :approve, :ship, :deliver], shipment, fn step, shipment ->
    Ash.update!(shipment, %{}, Keyword.put(opts, :action, step))
  end)
end

# The rest comes last, so that the random values above stay the same.

# The probes of the fermenters and the brite tanks: the last reading of each
# (a reading sends no notification, `except` of the tank's realtime).
for tank <- fermenters,
    do:
      Ash.update!(
        tank,
        %{temperature_c: Decimal.new(if(tank.kind == :brite, do: "2.0", else: "19.5"))},
        Keyword.put(opts, :action, :record_temperature)
      )

# A brewer who left: on the team's page, without new batches.
Staff
|> Ash.Changeset.for_create(
  :create,
  %{
    name: "Tom Becker",
    role: :brewer,
    email: "tom.becker@brewery.test",
    hired_on: days.(-2600),
    bio: "Brewed the first lagers of the brewery."
  },
  opts
)
|> Ash.create!()
|> Ash.update!(%{}, Keyword.put(opts, :action, :deactivate))

# A supplier that the brewery no longer orders from, with a note.
create.(Supplier, %{
  name: "Old Mill Malting",
  code: "OMILL",
  country: "Germany",
  rating: 2,
  active: false,
  contact_email: "info@oldmill.example",
  notes: "Late twice in a row; no new orders since the spring."
})

Ash.update!(
  malt_sup,
  %{notes: "Delivers on Tuesdays. Orders before Friday noon."},
  opts
)

# The notes of the team on the shipments that are on their way: the sales
# team and the manager, with a mention that notifies the driver's planner.
[sales_user, manager_user] =
  Enum.map(["sales@brewery.test", "manager@brewery.test"], fn email ->
    Enum.find(users, &(to_string(&1.email) == email))
  end)

shipment = fn number ->
  Shipment |> Ash.Query.filter(number == ^number) |> Ash.read_one!(opts)
end

for {number, author, body, mentions} <- [
      {"S-2026-006", sales_user,
       "The customer asks for the delivery before 10:00: the dock is at the back.", []},
      {"S-2026-006", manager_user, "Fine by me. Load the kegs last, they go out first.", []},
      {"S-2026-011", manager_user, "**Hold** this one until the payment is in, @Sam Lindqvist.",
       [sales_user.id]},
      {"S-2026-011", sales_user, "The payment is booked; I will submit it today.", []}
    ] do
  Ash.create!(
    Brewery.Production.Comment,
    %{shipment_id: shipment.(number).id, body: body, mentions: mentions},
    actor: author
  )
end

IO.puts("""
The brewery is ready. Sign in with one of:
  admin@brewery.test, manager@brewery.test, brewer@brewery.test,
  quality@brewery.test, sales@brewery.test, viewer@brewery.test
The password of each is "brewery-demo".
""")
