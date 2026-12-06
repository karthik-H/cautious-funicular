import { Router } from "express";
import { z } from "zod";
import { authenticate, requireRole } from "../../middleware/auth.js";
import { parse } from "../../middleware/validate.js";
import { createProduct, deleteProduct, getProduct, listProducts, updateProduct } from "./products.service.js";

export const productsRouter = Router();

const createSchema = z.object({
  name: z.string().trim().min(1).max(200),
  description: z.string().trim().max(5000),
});

const updateSchema = createSchema
  .partial()
  .refine((body) => Object.keys(body).length > 0, { message: "Provide at least one field to update" });

productsRouter.get("/", async (_req, res) => {
  res.json(await listProducts());
});

productsRouter.get("/:id", async (req, res) => {
  res.json(await getProduct(req.params.id));
});

productsRouter.post("/", authenticate, requireRole("ADMIN"), async (req, res) => {
  res.status(201).json(await createProduct(parse(createSchema, req.body)));
});

productsRouter.patch("/:id", authenticate, requireRole("ADMIN"), async (req, res) => {
  res.json(await updateProduct(req.params.id as string, parse(updateSchema, req.body)));
});

productsRouter.delete("/:id", authenticate, requireRole("ADMIN"), async (req, res) => {
  await deleteProduct(req.params.id as string);
  res.status(204).end();
});
