-- Retain the onboarding goal independently of the legacy cut/bulk energy direction.
alter table public.profiles add column if not exists training_goal_intent text;
alter table public.profiles add constraint profiles_training_goal_intent_check
    check (training_goal_intent is null or training_goal_intent in
      ('cut', 'bulk', 'buildMuscle', 'liftHeavier', 'returnToGym', 'generalStrength'));
