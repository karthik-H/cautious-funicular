import { beforeEach, describe, expect, it } from "vitest";
import { api, bearer, createUser, resetDb } from "./helpers.js";

beforeEach(resetDb);

describe("auth", () => {
  it("registers a user as CUSTOMER and never exposes the password hash", async () => {
    const res = await api()
      .post("/auth/register")
      .send({ name: "Ann", email: "Ann@Example.com", password: "password123" });

    expect(res.status).toBe(201);
    expect(res.body.token).toEqual(expect.any(String));
    expect(res.body.user).toMatchObject({ email: "ann@example.com", role: "CUSTOMER" });
    expect(res.body.user.passwordHash).toBeUndefined();
  });

  it("ignores a role supplied at registration", async () => {
    const res = await api()
      .post("/auth/register")
      .send({ name: "Eve", email: "eve@example.com", password: "password123", role: "ADMIN" });
    expect(res.body.user.role).toBe("CUSTOMER");
  });

  it("rejects duplicate emails", async () => {
    const body = { name: "Ann", email: "ann@example.com", password: "password123" };
    await api().post("/auth/register").send(body);
    const res = await api().post("/auth/register").send(body);
    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe("EMAIL_TAKEN");
  });

  it("validates input", async () => {
    const res = await api().post("/auth/register").send({ name: "", email: "nope", password: "short" });
    expect(res.status).toBe(400);
    expect(res.body.error.code).toBe("BAD_REQUEST");
  });

  it("logs in with correct credentials and rejects wrong ones", async () => {
    await api().post("/auth/register").send({ name: "Ann", email: "ann@example.com", password: "password123" });

    const ok = await api().post("/auth/login").send({ email: "ann@example.com", password: "password123" });
    expect(ok.status).toBe(200);

    const me = await api().get("/users/me").set(bearer(ok.body.token));
    expect(me.body.email).toBe("ann@example.com");

    const bad = await api().post("/auth/login").send({ email: "ann@example.com", password: "wrong-pass" });
    expect(bad.status).toBe(401);
  });

  it("rejects missing or invalid tokens", async () => {
    expect((await api().get("/users/me")).status).toBe(401);
    expect((await api().get("/users/me").set(bearer("garbage"))).status).toBe(401);
  });
});

describe("users", () => {
  it("lets only admins list users and change roles", async () => {
    const admin = await createUser("ADMIN");
    const customer = await createUser("CUSTOMER");

    expect((await api().get("/users").set(bearer(customer.token))).status).toBe(403);
    expect((await api().get("/users").set(bearer(admin.token))).body).toHaveLength(2);

    const promote = await api()
      .patch(`/users/${customer.user.id}/role`)
      .set(bearer(admin.token))
      .send({ role: "ADMIN" });
    expect(promote.status).toBe(200);
    expect(promote.body.role).toBe("ADMIN");

    // The role is read from the database, so the old token now has admin rights.
    expect((await api().get("/users").set(bearer(customer.token))).status).toBe(200);
  });
});
