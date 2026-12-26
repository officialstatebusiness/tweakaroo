using System;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.Json.Serialization.Metadata;

namespace Tweakaroo
{
    /// Settings files can be edited by hand or written by a newer version, so one value we can't
    /// use must cost only that setting, never the whole file. A null or an unrecognised choice is
    /// not assigned, which leaves the property at the default from its initialiser.
    static class TolerantJson
    {
        public static JsonSerializerOptions Options() => new()
        {
            WriteIndented = true,
            Converters = { new EnumNames() },
            TypeInfoResolver = new DefaultJsonTypeInfoResolver { Modifiers = { SkipUnusableValues } },
        };

        static void SkipUnusableValues(JsonTypeInfo type)
        {
            foreach (var property in type.Properties)
            {
                var set = property.Set;
                if (set == null) continue;
                property.Set = (target, value) =>
                {
                    bool unusable = value == null || value is Enum e && !Enum.IsDefined(e.GetType(), e);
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
