using System;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using System.Text.Json.Serialization.Metadata;

namespace Tweakaroo
{
    /// Settings files can be edited by hand or written by a newer version, so one value we can't
    /// use must cost only that setting, never the whole file. A null, an unrecognised choice or a
    /// value of the wrong type is not assigned, which leaves the property at the default from its
    /// initialiser.
    ///
    /// Limits: one bad entry costs a whole list or dictionary of plain values (only lists of records
    /// are looked into); an unrecognised name in a list of enums stays there as -1; dictionaries
    /// keyed by an enum aren't supported.
    static class TolerantJson
    {
        public static JsonSerializerOptions Options() => new()
        {
            WriteIndented = true,
            Converters = { new EnumNames() },
            TypeInfoResolver = new DefaultJsonTypeInfoResolver { Modifiers = { SkipUnusableValues } },
        };

        public static T Read<T>(string json, JsonSerializerOptions options)
        {
            try { return JsonSerializer.Deserialize<T>(json, options); }
            catch (JsonException)
            {
                // A value of the wrong type (or null for a number or switch) is rejected by the
                // serialiser before any setter sees it. Cut those out and read the rest.
                var root = JsonNode.Parse(json);   // still throws if the text isn't JSON at all
                RemoveUnreadable(root, options.GetTypeInfo(typeof(T)), options);
                return root.Deserialize<T>(options);
            }
        }

        static void RemoveUnreadable(JsonNode node, JsonTypeInfo type, JsonSerializerOptions options)
        {
            if (node is JsonObject record && type.Kind == JsonTypeInfoKind.Object)
            {
                foreach (var property in type.Properties)
                {
                    if (!record.TryGetPropertyValue(property.Name, out var value)) continue;
                    // Inside first, so a bad field in a section doesn't take the section with it.
                    RemoveUnreadable(value, options.GetTypeInfo(property.PropertyType), options);
                    if (!Readable(value, property.PropertyType, options)) record.Remove(property.Name);
                }
            }
            else if (node is JsonArray list && type.Kind == JsonTypeInfoKind.Enumerable)
            {
                var entry = options.GetTypeInfo(type.ElementType);
                if (entry.Kind != JsonTypeInfoKind.Object) return;
                for (int i = list.Count - 1; i >= 0; i--)
                    if (list[i] is JsonObject) RemoveUnreadable(list[i], entry, options);
                    else list.RemoveAt(i);   // not a record at all
            }
        }

        static bool Readable(JsonNode value, Type type, JsonSerializerOptions options)
        {
            try { JsonSerializer.Deserialize(value, type, options); return true; }
            catch (JsonException) { return false; }
        }

        static void SkipUnusableValues(JsonTypeInfo type)
        {
            foreach (var property in type.Properties)
            {
                var set = property.Set;
                if (set == null) continue;
                bool nullMeansSomething = Nullable.GetUnderlyingType(property.PropertyType) != null;
                property.Set = (target, value) =>
                {
                    bool unusable = value == null && !nullMeansSomething
                        || value is Enum e && !Enum.IsDefined(e.GetType(), e);
                    if (!unusable) set(target, value);
                };
            }
        }

        /// Saves enums by name. Reads a name in any case, or a number.
        sealed class EnumNames : JsonConverterFactory
        {
            public override bool CanConvert(Type type) => type.IsEnum;
            public override JsonConverter CreateConverter(Type type, JsonSerializerOptions options) =>
                (JsonConverter)Activator.CreateInstance(typeof(Converter<>).MakeGenericType(type));

            sealed class Converter<T> : JsonConverter<T> where T : struct, Enum
            {
                /// No settings enum uses -1, so the property setter above recognises it and skips it.
                static readonly T Unrecognised = (T)Enum.ToObject(typeof(T), -1);

                public override bool HandleNull => true;

                public override T Read(ref Utf8JsonReader reader, Type type, JsonSerializerOptions options)
                {
                    if (reader.TokenType == JsonTokenType.String)
                        return Enum.TryParse(reader.GetString(), true, out T named) ? named : Unrecognised;
                    if (reader.TokenType == JsonTokenType.Number)
                        return reader.TryGetInt32(out var number) ? (T)Enum.ToObject(typeof(T), number) : Unrecognised;
                    reader.Skip();   // an object or array: step over all of it
                    return Unrecognised;
                }

                public override void Write(Utf8JsonWriter writer, T value, JsonSerializerOptions options) =>
                    writer.WriteStringValue(value.ToString());
            }
        }
    }
}
