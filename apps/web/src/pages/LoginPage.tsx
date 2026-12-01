/**
 * Login screen. Shares layout + validation with the signup screen.
 *
 * Failure is surfaced GENERICALLY: never revealing whether the email exists.
 * On success, phase flips to "authenticated" and the RedirectIfAuthenticated
 * guard wrapping this page navigates to the intended destination.
 */
import { type FormEvent, useEffect, useRef, useState } from "react";
import { Link, Navigate, useLocation } from "react-router-dom";
import { AuthLayout } from "@/components/AuthLayout";
import { Field } from "@/components/Field";
import { ApiException } from "@/lib/api";
import { validateEmail, validatePassword } from "@/lib/authValidation";
import { useT } from "@/lib/i18n";
import { errorBoxClass, submitButtonClass } from "@/lib/ui";
import { useAuthStore } from "@/store/authStore";

export function LoginPage() {
  const t = useT();
  const login = useAuthStore((s) => s.login);
  const setupRequired = useAuthStore((s) => s.status?.setup_required ?? false);
  const registrationEnabled = useAuthStore((s) => s.status?.registration_enabled ?? false);
  const resetAvailable = useAuthStore((s) => s.status?.reset_available ?? false);
  const location = useLocation();

  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [emailError, setEmailError] = useState<string | null>(null);
  const [passwordError, setPasswordError] = useState<string | null>(null);
  const [formError, setFormError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  const emailRef = useRef<HTMLInputElement>(null);
  const passwordRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    emailRef.current?.focus();
  }, []);

  // On a first-run instance there is no account to sign into, send them to signup.
  if (setupRequired) {
    return <Navigate to="/signup" replace state={location.state} />;
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setFormError(null);
    const eErr = validateEmail(email);
    const pErr = validatePassword(password);
    setEmailError(eErr);
    setPasswordError(pErr);
    if (eErr) {
      emailRef.current?.focus();
      return;
    }
    if (pErr) {
      passwordRef.current?.focus();
      return;
    }
    setSubmitting(true);
    try {
      await login(email.trim(), password);
      // Success: RedirectIfAuthenticated navigates away on the phase change.
    } catch (err) {
      // Never differentiate "no such email" from "wrong password".
      if (err instanceof ApiException && (err.status === 400 || err.status === 401)) {
        setFormError(t("Incorrect email or password."));
      } else {
        setFormError(t("Couldn't sign in. Please try again."));
      }
      setSubmitting(false);
      passwordRef.current?.focus();
    }
  }

  return (
    <AuthLayout
      title={t("Sign in")}
      subtitle={t("Sign in to your OpenCaptions account.")}
      footer={
        registrationEnabled ? (
          <>
            {t("Need an account?")}{" "}
            <Link to="/signup" className="font-medium text-foreground underline hover:opacity-80">
              {t("Create one")}
            </Link>
          </>
        ) : null
      }
    >
      <form onSubmit={onSubmit} className="space-y-4" noValidate>
        {formError && (
          <div role="alert" className={errorBoxClass}>
            {formError}
          </div>
        )}
        <Field
          id="email"
          label={t("Email")}
          error={emailError}
          ref={emailRef}
          type="email"
          autoComplete="email"
          inputMode="email"
          value={email}
          onChange={(e) => setEmail(e.target.value)}
          data-testid="auth-email"
        />
        <Field
          id="password"
          label={t("Password")}
          error={passwordError}
          ref={passwordRef}
          type="password"
          autoComplete="current-password"
          value={password}
          onChange={(e) => setPassword(e.target.value)}
          data-testid="auth-password"
        />
        {resetAvailable && (
          <div className="text-right">
            <Link
              to="/forgot-password"
              data-testid="forgot-password-link"
              className="text-sm font-medium text-muted-foreground underline hover:text-foreground"
            >
              {t("Forgot password?")}
            </Link>
          </div>
        )}
        <button
          type="submit"
          disabled={submitting}
          data-testid="auth-submit"
          className={submitButtonClass}
        >
          {submitting ? t("Signing in…") : t("Sign in")}
        </button>
      </form>
    </AuthLayout>
  );
}
