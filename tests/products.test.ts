import { beforeEach, describe, expect, it } from "vitest";
import { api, bearer, createProduct, createUser, resetDb } from "./helpers.js";

beforeEach(resetDb);

describe("products", () => {
  it("lets admins create a product that starts with 0 stock", async () => {
    const admin = await createUser("ADMIN");
    const res = await api()
      .post("/products")
      .set(bearer(admin.token))
      .send({ name: "Mouse", description: "Wireless mouse" });

    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ name: "Mouse", description: "Wireless mouse", quantityAvailable: 0 });
  });

  it("forbids customers from managing products", async () => {
    const customer = await createUser("CUSTOMER");
    const product = await createProduct();

    expect((await api().post("/products").set(bearer(customer.token)).send({ name: "x", description: "y" })).status).toBe(403);
    expect((await api().patch(`/products/${product.id}`).set(bearer(customer.token)).send({ name: "x" })).status).toBe(403);
    expect((await api().delete(`/products/${product.id}`).set(bearer(customer.token))).status).toBe(403);
  });

  it("lists and fetches products publicly with available quantity", async () => {
    const product = await createProduct(7);

    const list = await api().get("/products");
    expect(list.status).toBe(200);
    expect(list.body).toHaveLength(1);

    const one = await api().get(`/products/${product.id}`);
    expect(one.body.quantityAvailable).toBe(7);

    expect((await api().get("/products/does-not-exist")).status).toBe(404);
  });

  it("updates and deletes products", async () => {
    const admin = await createUser("ADMIN");
    const product = await createProduct();

    const updated = await api().patch(`/products/${product.id}`).set(bearer(admin.token)).send({ description: "New" });
    expect(updated.body.description).toBe("New");

    expect((await api().patch(`/products/${product.id}`).set(bearer(admin.token)).send({})).status).toBe(400);

    expect((await api().delete(`/products/${product.id}`).set(bearer(admin.token))).status).toBe(204);
    expect((await api().get(`/products/${product.id}`)).status).toBe(404);
  });
});
