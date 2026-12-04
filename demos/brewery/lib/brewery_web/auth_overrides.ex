defmodule BreweryWeb.AuthOverrides do
  @moduledoc """
  The classes of the AshAuthentication pages (sign in, register, reset, sign
  out): the styles are in `assets/src/styles/auth.css`, from the theme.
  """
  use AshAuthentication.Phoenix.Overrides

  alias AshAuthentication.Phoenix.{Components, ResetLive, SignInLive, SignOutLive}

  override SignInLive do
    set :root_class, "auth-page"
  end

  override SignOutLive do
    set :root_class, "auth-page"
  end

  override ResetLive do
    set :root_class, "auth-page"
  end

  override Components.SignOut do
    set :root_class, "auth-card"
    set :h2_class, "auth-title"
    set :info_text_class, "auth-text"
    set :button_class, "auth-button"
  end

  override Components.Reset do
    set :root_class, "auth-card"
    set :strategy_class, "auth-strategy"
  end

  override Components.Reset.Form do
    set :label_class, "auth-title"
    set :spacer_class, "auth-spacer"
  end

  override Components.SignIn do
    set :root_class, "auth-card"
    set :strategy_class, "auth-strategy"
    set :authentication_error_container_class, "auth-error"
    set :authentication_error_text_class, "auth-error__text"
  end

  override Components.Banner do
    set :root_class, "auth-banner"
    set :href_class, "auth-banner__link"
    set :href_url, "/"
    set :image_url, nil
    set :dark_image_url, nil
    set :image_class, "auth-banner__image"
    set :dark_image_class, "auth-banner__image auth-banner__image--dark"
    set :text_class, "auth-banner__text"
    set :text, "Brewery"
  end

  override Components.HorizontalRule do
    set :root_class, "auth-rule"
    set :hr_outer_class, "auth-rule__outer"
    set :hr_inner_class, "auth-rule__line"
    set :text_outer_class, "auth-rule__text-outer"
    set :text_inner_class, "auth-rule__text"
  end

  override Components.Flash do
    set :message_class_info, "auth-flash auth-flash--info"
    set :message_class_error, "auth-flash auth-flash--error"
  end

  override Components.Password do
    set :root_class, "auth-password"
    set :interstitial_class, "auth-links"
    set :toggler_class, "auth-link"
    set :hide_class, "auth-hidden"
  end

  override Components.Password.SignInForm do
    set :label_class, "auth-title"
    set :slot_class, "auth-slot"
  end

  override Components.Password.RegisterForm do
    set :label_class, "auth-title"
    set :slot_class, "auth-slot"
  end

  override Components.Password.ResetForm do
    set :label_class, "auth-title"
    set :slot_class, "auth-slot"
  end

  override Components.Password.Input do
    set :field_class, "auth-field"
    set :label_class, "auth-label"
    set :input_class, "auth-input"
    set :input_class_with_error, "auth-input auth-input--error"
    set :submit_class, "auth-button"
    set :error_ul, "auth-errors"
    set :remember_me_class, "auth-remember"
    set :checkbox_class, "auth-checkbox"
    set :checkbox_label_class, "auth-checkbox-label"
  end
end
